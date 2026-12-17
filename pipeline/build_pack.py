#!/usr/bin/env python3
"""Write a Pocket Archive asset pack (.papack) from a built catalog.sqlite and local images.

Format v1 (streaming, resumable, no compression - AVIF/PNG are already compressed):
    b'PAPACK01' | u64 LE manifest_len | manifest JSON (utf-8) | entry bytes, back to back, in manifest order
manifest = {format:1, pack_version, created, fixture, catalog_sha256, total_bytes,
            entries:[{path, size, sha256}]}   # first entry is always catalog.sqlite
The iPhone importer checks free space from total_bytes, verifies each entry's sha256 while
streaming into a staging folder, can resume from the last verified entry, and only then
atomically swaps the staging folder in as the active catalog.

    python -I pipeline/build_pack.py --root "C:/.../Pocket Archiveq" --catalog ../PocketArchiveWork/pack/catalog.sqlite \
        --out ../PocketArchiveWork/PocketArchive-2026-12-16.papack [--scanner ../PocketArchiveWork/scanner-pack]
--scanner adds the files build_scanner.py wrote, under scanner/ (matcher weights, EN/JA index, licences).
"""
import argparse, datetime, hashlib, json, pathlib, sqlite3, struct, sys

MAGIC = b'PAPACK01'


def sha256(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--scanner', type=pathlib.Path, help='folder written by build_scanner.py')
    a = ap.parse_args()
    root = a.root.resolve()
    db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
    fixture = db.execute("SELECT value FROM meta WHERE key='fixture'").fetchone()[0] == '1'
    srcdirs = {'cardcorpus-img-480': root / 'pokemon_images_480' / 'images',
               'cardcorpus-hf-960': root / 'pokemon_images_hf960' / 'images'}
    files = [('catalog.sqlite', a.catalog, sha256(a.catalog))]
    for iid, path, src, digest in db.execute('SELECT image_id, file, source, sha256 FROM images ORDER BY image_id'):
        files.append((path, srcdirs[src] / f'{iid}.avif', digest))
    for (dex, art) in db.execute('SELECT dex, artwork FROM species WHERE artwork IS NOT NULL ORDER BY dex'):
        p = root / 'PokemonAssets' / 'PokemonArtwork' / 'shared' / f'{dex:04d}' / 'official.png'
        files.append((art, p, sha256(p)))
    if db.execute("SELECT 1 FROM sqlite_master WHERE name='set_info'").fetchone():
        for (rel,) in db.execute('SELECT logo_file FROM set_info WHERE logo_file IS NOT NULL UNION SELECT symbol_file FROM set_info WHERE symbol_file IS NOT NULL'):
            p = root / 'pokemon_set_marks' / rel.removeprefix('marks/')
            files.append((rel, p, sha256(p)))
    db.close()
    if a.scanner:
        if not (a.scanner / 'config.json').exists() or not (a.scanner / 'LICENSE-DINOv3.md').exists():
            raise SystemExit(f'{a.scanner}: not a build_scanner.py folder')
        files += [(f'scanner/{p.name}', p, sha256(p)) for p in sorted(a.scanner.iterdir()) if p.is_file()]
    entries = [{'path': rel, 'size': p.stat().st_size, 'sha256': h} for rel, p, h in files]
    manifest = {'format': 1, 'pack_version': datetime.date.today().isoformat(), 'fixture': fixture,
                'created': datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds'),
                'catalog_sha256': files[0][2], 'total_bytes': sum(e['size'] for e in entries), 'entries': entries}
    blob = json.dumps(manifest, separators=(',', ':')).encode()
    tmp = a.out.with_suffix('.partial')
    with tmp.open('wb') as f:
        f.write(MAGIC + struct.pack('<Q', len(blob)) + blob)
        for i, (rel, p, h) in enumerate(files):
            data = p.read_bytes()
            if hashlib.sha256(data).hexdigest() != h:
                raise SystemExit(f'checksum changed on disk: {p}')
            f.write(data)
            if i % 5000 == 0:
                print(f'{i}/{len(files)}', flush=True)
    tmp.replace(a.out)
    print(f'wrote {a.out} ({manifest["total_bytes"] / 1e9:.2f} GB payload, {len(entries)} entries)')


if __name__ == '__main__':
    sys.exit(main())
