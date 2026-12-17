#!/usr/bin/env python3
"""Build the scanner part of a local asset pack from the CardCorpus scanner release on Hugging Face.

Writes into --out (never into the repo):
    matcher.safetensors   the matcher, unchanged (DINOv3 License: it travels with LICENSE-DINOv3.md and NOTICE)
    index.f16             rows x 512 little-endian float16 fingerprints, English and Japanese rows only
    prints.txt            one card id per row (the catalog's id: "<set>/<card>")
    config.json           release, revision, row count, similarity floor
    LICENSE.md, NOTICE, LICENSE-DINOv3.md, LICENSE-Apache-2.0.txt
build_pack.py --scanner <out> adds them to the pack under scanner/. Every downloaded file is checked against the
release's SHA-256 (pinned below). Only numpy is needed.

    python -I pipeline/build_scanner.py --out ../PocketArchiveWork/scanner-pack [--catalog <catalog.sqlite>] [--snapshot <hf snapshot dir>]
"""
import argparse, gzip, hashlib, json, pathlib, shutil, sqlite3, sys, urllib.request

import numpy as np

REPO, REVISION, RELEASE = 'cardcorpus/pokemon-card-scanner', '6a315ae6c3608c034406355be9f33236e11c4c55', '2026-12-16'
SHA256 = {
    'LICENSE.md': 'df6d3d869c794834a469800d4bd5a7efc5f42190920aa9be85c4be7bacbeb68a',
    'NOTICE': '441c00aa4eefe826cef4cf2faaebca65134eb81fab9d59da6afbe901abbd1f15',
    'LICENSES/DINOv3-License.md': '25d122eb8f5b880fd23c736fb6ea8018ee45c12237e00b8a86d14c653904999e',
    'LICENSES/Apache-2.0.txt': 'c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4',
    'models/matcher.safetensors': 'f7a8f7ae39647f4174e850ecf0ea4cf777c6f4987103ef26002749dc4249b721',
    'index/embeddings.npy': 'cb92a85083839e23d12cd34dff9a472c5926be2027a842efe331aa05305d5608',
    'index/rows.json': 'b353b997ef4de85fca02b0c5e9e3f4cde1b17452ad9d76b153b1aeb444c379ec',
    'index/cards.jsonl.gz': '6db7828178f47e9a572f1097f122d0e759dccb1b9846e1a01e72557e5ddef26f',
    'index/dupe-groups.json': '66f60a76ce5437989eb2ef847e0311c5ebff86a076f4762400886769295eb80e',
}
CATALOGS = {'english', 'japanese'}
# Below this cosine the app shows "no match" instead of candidates (upstream rules.junk_sim).
SIM_FLOOR = 0.70


def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def fetch(name, snapshot, cache):
    p = (snapshot / name) if snapshot else (cache / name)
    if not p.exists():
        p.parent.mkdir(parents=True, exist_ok=True)
        url = f'https://huggingface.co/{REPO}/resolve/{REVISION}/{name}'
        print('download', url, flush=True)
        req = urllib.request.Request(url, headers={'User-Agent': 'pocket-archive-build-scanner/1.0'})
        with urllib.request.urlopen(req) as r, open(p.with_suffix(p.suffix + '.part'), 'wb') as f:
            shutil.copyfileobj(r, f, 1 << 20)
        p.with_suffix(p.suffix + '.part').replace(p)
    if sha256(p) != SHA256[name]:
        raise SystemExit(f'{name}: checksum does not match the pinned release')
    return p


def rows_and_prints(get, keep_print):
    """[(row, print)] for index rows whose card (or, for a print-less second view, its picture group's first card
    with a print, as upstream's Scanner does) is in an English or Japanese catalog."""
    handles = json.loads(get('index/rows.json').read_text())
    groups = json.loads(get('index/dupe-groups.json').read_text())
    cards = {}
    with gzip.open(get('index/cards.jsonl.gz'), 'rt', encoding='utf-8') as f:
        for line in f:
            r = json.loads(line)
            r['print'] = r.get('print') or (f"{r['set']}/{r['card']}" if r.get('set') and r.get('card') else None)
            r.setdefault('catalog', r.get('family'))
            cards[r['handle']] = r
    first = {}
    for h, r in cards.items():
        g = groups.get(h)
        if g and r['print']:
            first.setdefault(g, h)
    out = []
    for i, h in enumerate(handles):
        r = cards.get(h) or {}
        if not r.get('print'):
            r = cards.get(first.get(groups.get(h, ''), ''), {})
        if r.get('print') and r.get('catalog') in CATALOGS and keep_print(r['print']):
            out.append((i, r['print']))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', type=pathlib.Path, help='keep only rows whose card is in this catalog.sqlite')
    ap.add_argument('--snapshot', type=pathlib.Path, help='a local Hugging Face snapshot of the release')
    ap.add_argument('--cache', type=pathlib.Path, help='download folder (default: <out>/../scanner-download)')
    a = ap.parse_args()
    cache = a.cache or a.out.parent / 'scanner-download'
    get = lambda n: fetch(n, a.snapshot, cache)

    keep = lambda p: True
    if a.catalog:
        db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
        ids = {r[0] for r in db.execute('SELECT id FROM cards')}
        db.close()
        keep = ids.__contains__
    kept = rows_and_prints(get, keep)
    emb = np.load(get('index/embeddings.npy'), mmap_mode='r')
    idx = np.array([i for i, _ in kept])
    sub = np.asarray(emb[idx], dtype='<f2')
    norms = np.linalg.norm(sub.astype(np.float32), axis=1)
    if not np.allclose(norms, 1.0, atol=2e-3):
        raise SystemExit('index rows are not unit length')

    a.out.mkdir(parents=True, exist_ok=True)
    sub.tofile(a.out / 'index.f16')
    (a.out / 'prints.txt').write_bytes('\n'.join(p for _, p in kept).encode('utf-8'))   # LF on every OS: the app splits on \n
    shutil.copyfile(get('models/matcher.safetensors'), a.out / 'matcher.safetensors')
    for src, dst in (('LICENSE.md', 'LICENSE.md'), ('NOTICE', 'NOTICE'), ('LICENSES/DINOv3-License.md', 'LICENSE-DINOv3.md'),
                     ('LICENSES/Apache-2.0.txt', 'LICENSE-Apache-2.0.txt')):
        shutil.copyfile(get(src), a.out / dst)
    config = {'format': 1, 'release': RELEASE, 'repo': REPO, 'revision': REVISION, 'rows': len(kept),
              'prints': len({p for _, p in kept}), 'dim': 512, 'sim_floor': SIM_FLOOR,
              'matcher_sha256': SHA256['models/matcher.safetensors']}
    (a.out / 'config.json').write_text(json.dumps(config, indent=1), encoding='utf-8')
    print(json.dumps(config))


if __name__ == '__main__':
    sys.exit(main())
