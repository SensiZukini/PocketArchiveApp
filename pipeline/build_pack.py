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
Format v3 is the same file, split: every part is a .papack of its own with format:3, part, parts and pack_total_bytes in
its manifest and the same catalog_sha256. --part-size writes <out>-NN-of-MM.papack files no larger than that many bytes.
Part 1 holds the catalog; images.part and pack_files (every other file) say which part holds what, so the app can tell
which parts it still needs and take the files it already has from the installed catalog. --since names the parts of the
pack people have now: whatever is new since then goes first, into parts that hold nothing else, so an update takes only those;
--only-new writes no others. (Format v2, the packs of 2026-12-23, had the artwork and logos in part 1 and no pack_files.)
--scanner adds what build_scanner.py wrote, under scanner/ (models, index of card fingerprints, licences).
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
    manifest = {'format': 3 if extra else 1, 'pack_version': datetime.date.today().isoformat(), 'fixture': fixture,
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
    ap.add_argument('--since', type=pathlib.Path, nargs='+', default=[], help='every part of the previous pack: files it lacks go into the first parts')
    ap.add_argument('--only-new', action='store_true', help='with --since: write only the parts an app with the previous pack needs')
    ap.add_argument('--reserve', type=int, default=8 << 20, help='room left in part 1 for the catalog to grow when the part numbers go in')
    a = ap.parse_args()
    if a.only_new and not (a.since and a.part_size):
        raise SystemExit('--only-new needs --since and --part-size')
    root = a.root.resolve()
    catalog = a.catalog
    if a.part_size:   # the part numbers go into a copy: the catalog itself is packed, so they must be in it before it is hashed
        catalog = a.out.with_suffix('.catalog.sqlite')
        shutil.copyfile(a.catalog, catalog)
        w = sqlite3.connect(catalog)
        w.execute('ALTER TABLE images ADD COLUMN part INTEGER NOT NULL DEFAULT 1')
        w.execute('CREATE TABLE pack_files (file TEXT PRIMARY KEY, sha256 TEXT NOT NULL, bytes INTEGER NOT NULL, part INTEGER NOT NULL)')
        w.commit(); w.close()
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
        base += [(f'scanner/{p.relative_to(a.scanner).as_posix()}', p, sha256(p)) for p in sorted(a.scanner.rglob('*')) if p.is_file()]   # a .mlpackage is a folder
    if not a.part_size:
        db.close()
        digest = sha256(catalog)
        write_pack(a.out, [('catalog.sqlite', catalog, digest)] + [f for _, f in pictures] + base, {}, fixture, digest)
        return

    # What an installed app lacks first, then the rest; the scanner before the artwork, and pictures in set order, so a part
    # holds neighbouring sets.
    order = {}
    for n, (iid,) in enumerate(db.execute("""SELECT v.image_id FROM variants v JOIN cards c ON c.id=v.card_id JOIN sets s ON s.id=c.set_id
                                             WHERE v.image_exact=1 ORDER BY s.sort, c.sort, v.sort""")):
        order.setdefault(iid, n)
    db.close()
    installed = {}
    for pack in a.since:
        with pack.open('rb') as f:
            if f.read(8) != MAGIC:
                raise SystemExit(f'{pack}: not a .papack')
            installed.update({e['path']: e['sha256'] for e in json.loads(f.read(struct.unpack('<Q', f.read(8))[0]))['entries']})
    pictures.sort(key=lambda x: order.get(x[0], 1 << 40))
    rest = [(None, f) for f in sorted(base, key=lambda f: not f[0].startswith('scanner/'))] + pictures
    has = lambda f: installed.get(f[0]) == f[2]
    rest.sort(key=lambda x: has(x[1]))
    parts, room, new = [[]], a.part_size - packed_size([('catalog.sqlite', catalog, '')]) - a.reserve, 1
    for n, (iid, f) in enumerate(rest):
        need = packed_size([f]) - 4096
        if need > room or (a.since and has(f) and (n == 0 or not has(rest[n - 1][1]))):
            parts.append([]); room = a.part_size - 4096
        if not has(f):
            new = len(parts)
        parts[-1].append((iid, f)); room -= need
    w = sqlite3.connect(catalog)
    w.executemany('UPDATE images SET part=? WHERE image_id=?', [(n, iid) for n, part in enumerate(parts, 1) for iid, _ in part if iid])
    w.executemany('INSERT INTO pack_files VALUES (?,?,?,?)', [(f[0], f[2], f[1].stat().st_size, n) for n, part in enumerate(parts, 1) for iid, f in part if not iid])
    w.commit(); w.close()
    digest = sha256(catalog)
    total = catalog.stat().st_size + sum(f[1].stat().st_size for _, f in rest)
    for n, part in enumerate(parts, 1):
        if a.only_new and n > new:
            break
        files = ([('catalog.sqlite', catalog, digest)] if n == 1 else []) + [f for _, f in part]
        out = a.out.with_name(f'{a.out.stem}-{n:02d}-of-{len(parts):02d}.papack')
        write_pack(out, files, {'part': n, 'parts': len(parts), 'pack_total_bytes': total}, fixture, digest)
        if out.stat().st_size > a.part_size:
            raise SystemExit(f'{out.name} is larger than --part-size')
    if a.since:
        print(f'an app with the previous pack needs parts 1 to {new}')
    catalog.unlink()


if __name__ == '__main__':
    sys.exit(main())
