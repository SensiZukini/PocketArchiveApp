#!/usr/bin/env python3
"""Two packs for the simulator's install test: one whole, one newer in three parts. CI only, never published.

The fixture's metadata relabelled as a production catalog so the real importer accepts it, with a few made-up picture
files. The split pack's part 3 holds only a picture the whole pack already installed, so the app must not ask for it.

    python3 scripts/make_ci_packs.py --out /tmp/cipack
"""
import argparse, hashlib, pathlib, shutil, sqlite3, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--out', required=True, type=pathlib.Path); out = ap.parse_args().out
    for name, bodies, split in (('whole', {'pokemon': b'small', 'trainer': b'same'}, []),
                                ('parts', {'pokemon': b'large', 'trainer': b'same'}, ['--part-size', '9000000', '--reserve', '0'])):
        time.sleep(1.1)   # packs say to the second when they were made, and the second one has to be the newer one
        root = out / name; pics = root / 'pokemon_images_hf960' / 'images'; pics.mkdir(parents=True, exist_ok=True)
        cat = root / 'catalog.sqlite'; shutil.copyfile(ROOT / 'PocketArchive/Resources/Fixture/catalog.sqlite', cat)
        db = sqlite3.connect(cat)
        db.execute("UPDATE meta SET value='0' WHERE key='fixture'"); db.execute("UPDATE gates SET enabled=1 WHERE section='catalog'")
        db.execute("UPDATE meta SET value=? WHERE key='built_at'", (f'2026-12-2{len(split)}',))
        for kind, body in bodies.items():
            iid, = db.execute("""SELECT v.image_id FROM variants v JOIN cards c ON c.id=v.card_id WHERE c.card_type=? AND v.image_id IS NOT NULL
                                 AND (SELECT COUNT(*) FROM card_species s WHERE s.card_id=c.id)=? ORDER BY c.id, v.sort LIMIT 1""", (kind, int(kind == 'pokemon'))).fetchone()
            data = body * 1_400_000   # large enough to need parts of their own
            (pics / f'{iid}.avif').write_bytes(data)
            db.execute('INSERT INTO images(image_id, file, source, sha256, bytes) VALUES (?,?,?,?,?)', (iid, f'images/{iid[:2]}/{iid}.avif', 'cardcorpus-hf-960', hashlib.sha256(data).hexdigest(), len(data)))
            db.execute('UPDATE variants SET image_exact=1 WHERE image_id=?', (iid,))
        db.commit(); db.close()
        subprocess.run([sys.executable, str(ROOT / 'pipeline/build_pack.py'), '--root', str(root), '--catalog', str(cat), '--out', str(out / f'ci-{name}.papack'), *split], check=True)
    print(sorted(p.name for p in out.glob('*.papack')))


if __name__ == '__main__':
    main()
