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
Format v2 is the same file, split: every part is a .papack of its own with format:2, part, parts and pack_total_bytes in
its manifest and the same catalog_sha256. --part-size writes <out>-NN-of-MM.papack files no larger than that many bytes.
Part 1 holds the catalog, artwork, logos and symbols; images.part says which part holds each card picture, so the app can
tell which parts it still needs and take pictures it already has from the installed catalog. Pictures of cards without a
Pokémon come last, from the start of a part of their own: packs built before 2026-12-23 already hold them at 960 px.
--scanner adds the files build_scanner.py wrote, under scanner/ (matcher weights, EN/JA index, licences).
"""
import argparse, datetime, hashlib, json, pathlib, shutil, sqlite3, struct, sys

MAGIC = b'PAPACK01'


def sha256(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def write_pack(out, files, extra, fixture, catalog_sha):
    """files: (path in the pack, file on disk, sha256). Every file is read once and checked against its hash as it is copied."""
    entries = [{'path': rel, 'size': p.stat().st_size, 'sha256': h} for rel, p, h in files]
    manifest = {'format': 2 if extra else 1, 'pack_version': datetime.date.today().isoformat(), 'fixture': fixture,
                'created': datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds'),
                'catalog_sha256': catalog_sha, 'total_bytes': sum(e['size'] for e in entries), **extra, 'entries': entries}
    blob = json.dumps(manifest, separators=(',', ':')).encode()
    tmp = out.with_suffix('.partial')
    with tmp.open('wb') as f:
        f.write(MAGIC + struct.pack('<Q', len(blob)) + blob)
        for rel, p, h in files:
            data = p.read_bytes()
            if hashlib.sha256(data).hexdigest() != h:
                raise SystemExit(f'checksum changed on disk: {p}')
            f.write(data)
    tmp.replace(out)
    print(f'wrote {out.name} ({out.stat().st_size / 1e6:.0f} MB, {len(entries)} files)', flush=True)


def packed_size(files):
    """Bytes a part with these files takes: header, a generous manifest line per file, and the files."""
    return 4096 + sum(p.stat().st_size + len(rel) + 110 for rel, p, _ in files)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--scanner', type=pathlib.Path, help='folder written by build_scanner.py')
    ap.add_argument('--part-size', type=int, help='split into parts no larger than this many bytes')
    ap.add_argument('--reserve', type=int, default=8 << 20, help='room left in part 1 for the catalog to grow when the part numbers go in')
    a = ap.parse_args()
    root = a.root.resolve()
    catalog = a.catalog
    if a.part_size:   # the part numbers go into a copy: the catalog itself is packed, so they must be in it before it is hashed
        catalog = a.out.with_suffix('.catalog.sqlite')
        shutil.copyfile(a.catalog, catalog)
        w = sqlite3.connect(catalog)
        w.execute('ALTER TABLE images ADD COLUMN part INTEGER NOT NULL DEFAULT 1'); w.commit(); w.close()
    db = sqlite3.connect(f'file:{catalog}?mode=ro', uri=True)
    fixture = db.execute("SELECT value FROM meta WHERE key='fixture'").fetchone()[0] == '1'
    srcdirs = {'cardcorpus-img-480': root / 'pokemon_images_480' / 'images',
               'cardcorpus-hf-960': root / 'pokemon_images_hf960' / 'images'}
    pictures = [(iid, (path, srcdirs[src] / f'{iid}.avif', digest))
                for iid, path, src, digest in db.execute('SELECT image_id, file, source, sha256 FROM images ORDER BY image_id')]
    base = []
    for (dex, art) in db.execute('SELECT dex, artwork FROM species WHERE artwork IS NOT NULL ORDER BY dex'):
        p = root / 'PokemonAssets' / 'PokemonArtwork' / 'shared' / f'{dex:04d}' / 'official.png'
        base.append((art, p, sha256(p)))
    if db.execute("SELECT 1 FROM sqlite_master WHERE name='set_info'").fetchone():
        for (rel,) in db.execute('SELECT logo_file FROM set_info WHERE logo_file IS NOT NULL UNION SELECT symbol_file FROM set_info WHERE symbol_file IS NOT NULL'):
            p = root / 'pokemon_set_marks' / rel.removeprefix('marks/')
            base.append((rel, p, sha256(p)))
    if a.scanner:
        if not (a.scanner / 'config.json').exists() or not (a.scanner / 'LICENSE-DINOv3.md').exists():
            raise SystemExit(f'{a.scanner}: not a build_scanner.py folder')
        base += [(f'scanner/{p.name}', p, sha256(p)) for p in sorted(a.scanner.iterdir()) if p.is_file()]
    if not a.part_size:
        db.close()
        digest = sha256(catalog)
        write_pack(a.out, [('catalog.sqlite', catalog, digest)] + [f for _, f in pictures] + base, {}, fixture, digest)
        return

    # Card pictures in set order, so a part holds neighbouring sets; those without a Pokémon last.
    order, late = {}, {}
    for n, (cid, iid) in enumerate(db.execute("""SELECT v.card_id, v.image_id FROM variants v JOIN cards c ON c.id=v.card_id JOIN sets s ON s.id=c.set_id
                                                 WHERE v.image_exact=1 ORDER BY s.sort, c.sort, v.sort""")):
        order.setdefault(iid, n)
        late[iid] = late.get(iid, True) and not db.execute('SELECT 1 FROM card_species WHERE card_id=?', (cid,)).fetchone()
    db.close()
    pictures.sort(key=lambda x: (late.get(x[0], False), order.get(x[0], 1 << 40)))
    parts, room, held = [[]], a.part_size - packed_size([('catalog.sqlite', catalog, '')] + base) - a.reserve, False
    for iid, f in pictures:
        need = packed_size([f]) - 4096
        if need > room or (late.get(iid, False) and not held):
            parts.append([]); room = a.part_size - 4096
            held = held or late.get(iid, False)
        parts[-1].append((iid, f)); room -= need
    w = sqlite3.connect(catalog)
    w.executemany('UPDATE images SET part=? WHERE image_id=?', [(n + 1, iid) for n, part in enumerate(parts) for iid, _ in part])
    w.commit(); w.close()
    digest = sha256(catalog)
    total = catalog.stat().st_size + sum(p.stat().st_size for _, p, _ in base) + sum(f[1].stat().st_size for _, f in pictures)
    for n, part in enumerate(parts, 1):
        files = ([('catalog.sqlite', catalog, digest)] + base if n == 1 else []) + [f for _, f in part]
        out = a.out.with_name(f'{a.out.stem}-{n:02d}-of-{len(parts):02d}.papack')
        write_pack(out, files, {'part': n, 'parts': len(parts), 'pack_total_bytes': total}, fixture, digest)
        if out.stat().st_size > a.part_size:
            raise SystemExit(f'{out.name} is larger than --part-size')
    catalog.unlink()


if __name__ == '__main__':
    sys.exit(main())
