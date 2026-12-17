#!/usr/bin/env python3
"""Fetch only the missing EN/JA pictures from the pinned CardCorpus Hugging Face dataset.

Reads each Parquet shard over HTTP range requests: first the picture_id column, then only
the row groups that hold a missing id. Never fetches the whole 15 GB, never touches
img.cardcorpus.com. Verifies each picture's sha256 against the dataset's own column.
Resumable: already-saved, hash-verified pictures are skipped.

    python -I pipeline/fetch_hf_missing.py --root "C:/.../Pocket Archiveq"
"""
import argparse, csv, hashlib, io, json, pathlib, time, urllib.request
import pyarrow.parquet as pq

REPO = 'cardcorpus/pokemon-card-pictures'
UA = 'PocketArchive-pipeline/1.0 (personal offline catalog build)'


class HTTPFile(io.RawIOBase):
    """Seekable read-only file over HTTP Range requests, so pyarrow reads just what it needs."""

    def __init__(self, url):
        self.url, self.pos = url, 0
        req = urllib.request.Request(url, method='HEAD', headers={'User-Agent': UA})
        with urllib.request.urlopen(req, timeout=60) as r:
            self.size = int(r.headers['Content-Length'])
            self.url = r.url  # follow the redirect once to the CDN

    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.pos

    def seek(self, off, whence=0):
        self.pos = off if whence == 0 else self.pos + off if whence == 1 else self.size + off
        return self.pos

    def read(self, n=-1):
        if n is None or n < 0:
            n = self.size - self.pos
        if n == 0 or self.pos >= self.size:
            return b''
        end = min(self.pos + n, self.size) - 1
        for attempt in range(5):
            try:
                req = urllib.request.Request(self.url, headers={'User-Agent': UA, 'Range': f'bytes={self.pos}-{end}'})
                with urllib.request.urlopen(req, timeout=120) as r:
                    data = r.read()
                break
            except Exception:
                if attempt == 4:
                    raise
                time.sleep(2 ** attempt)
        self.pos += len(data)
        return data

    def readinto(self, b):
        d = self.read(len(b)); b[:len(d)] = d; return len(d)


def write_retry(path: pathlib.Path, data: bytes):
    tmp = path.with_suffix('.part')
    for attempt in range(6):  # OneDrive can lock files briefly
        try:
            tmp.write_bytes(data); tmp.replace(path); return
        except PermissionError:
            time.sleep(1 + attempt)
    raise


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--revision', default='c07ff034cc322b7e01d2568e4566ab1bc008d538')
    ap.add_argument('--missing', type=pathlib.Path, help='default: <root>/PocketArchiveWork/audit/missing_images.csv')
    ap.add_argument('--single-fallback', action='store_true', help='fetch ids absent from the HF copy one at a time')
    a = ap.parse_args()
    root = a.root.resolve()
    out = root / 'pokemon_images_hf960'
    (out / 'images').mkdir(parents=True, exist_ok=True)
    missing_csv = a.missing or root / 'PocketArchiveWork' / 'audit' / 'missing_images.csv'
    want = {r['image_id'] for r in csv.DictReader(missing_csv.open(encoding='utf-8'))}
    manifest_path = out / 'hf_manifest.csv'
    done = {}
    if manifest_path.exists():
        done = {r['picture_id']: r for r in csv.DictReader(manifest_path.open(encoding='utf-8'))}
    todo = {i for i in want if not (i in done and (out / 'images' / f'{i}.avif').exists())}
    print(f'{len(want)} missing ids, {len(todo)} still to fetch', flush=True)

    tree = json.loads(urllib.request.urlopen(urllib.request.Request(
        f'https://huggingface.co/api/datasets/{REPO}/tree/{a.revision}/data', headers={'User-Agent': UA})).read())
    shards = sorted(f['path'] for f in tree if f['path'].endswith('.parquet'))
    fields = ['picture_id', 'catalog', 'language', 'set_id', 'card_id', 'variant_id', 'width', 'height', 'bytes', 'sha256', 'shard', 'revision']
    rows = list(done.values())
    for shard in shards:
        if not todo:
            break
        url = f'https://huggingface.co/datasets/{REPO}/resolve/{a.revision}/{shard}'
        pf = pq.ParquetFile(HTTPFile(url))
        cats = set()
        for rg in range(pf.num_row_groups):
            meta = pf.read_row_group(rg, columns=['picture_id', 'catalog']).to_pydict()
            cats.update(meta['catalog'])
            if not todo.intersection(meta['picture_id']):
                continue
            t = pf.read_row_group(rg, columns=[f for f in fields[:10]] + ['image']).to_pylist()
            for r in t:
                pid = r['picture_id']
                if pid not in todo:
                    continue
                data = r['image']['bytes']
                if hashlib.sha256(data).hexdigest() != r['sha256']:
                    print('HASH MISMATCH', pid, flush=True); continue
                write_retry(out / 'images' / f'{pid}.avif', data)
                rows.append({**{k: r[k] for k in fields[:10]}, 'shard': shard, 'revision': a.revision})
                todo.discard(pid)
        print(f'{shard}: catalogs {sorted(cats)}; {len(todo)} left', flush=True)
        with manifest_path.open('w', newline='', encoding='utf-8') as f:
            w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(rows)
        if cats and cats.isdisjoint({'english', 'japanese'}):
            break  # rows are ordered EN, JA, then other languages: nothing further to find
    with (out / 'not_in_hf.csv').open('w', newline='', encoding='utf-8') as f:
        csv.writer(f).writerows([['picture_id'], *[[i] for i in sorted(todo)]])
    print(f'done: {len(want) - len(todo)} saved, {len(todo)} not found in revision {a.revision}', flush=True)
    if a.single_fallback and todo:
        # CardCorpus docs allow fetching single pictures; only the few absent from the HF copy, slowly.
        recipe = 'https://img.cardcorpus.com/s1/960/{id}.avif'
        with (out / 'single_fetch.csv').open('w', newline='', encoding='utf-8') as f:
            w = csv.writer(f); w.writerow(['picture_id', 'status', 'sha256'])
            for pid in sorted(todo):
                try:
                    data = urllib.request.urlopen(urllib.request.Request(recipe.format(id=pid), headers={'User-Agent': UA}), timeout=60).read()
                    if not (data[4:8] == b'ftyp' and (b'avif' in data[:64] or b'avis' in data[:64])):
                        raise ValueError('not AVIF')
                    write_retry(out / 'images' / f'{pid}.avif', data)
                    w.writerow([pid, 'saved', hashlib.sha256(data).hexdigest()])
                except Exception as e:
                    w.writerow([pid, f'failed: {e}', ''])
                time.sleep(1.5)
        print('single fallback written to single_fetch.csv', flush=True)


if __name__ == '__main__':
    main()
