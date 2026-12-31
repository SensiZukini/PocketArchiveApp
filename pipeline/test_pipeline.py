"""Pipeline tests that run in CI without the private local library (stdlib only)."""
import hashlib, json, pathlib, sqlite3, struct, subprocess, sys, tempfile, unittest

HERE = pathlib.Path(__file__).resolve().parent
FIXTURE = HERE.parent / 'PocketArchive' / 'Resources' / 'Fixture' / 'catalog.sqlite'


def read_pack(path):
    with open(path, 'rb') as f:
        assert f.read(8) == b'PAPACK01'
        n = struct.unpack('<Q', f.read(8))[0]
        m = json.loads(f.read(n))
        for e in m['entries']:
            data = f.read(e['size'])
            assert hashlib.sha256(data).hexdigest() == e['sha256'], e['path']
        assert f.read(1) == b''
    return m


class FixtureCatalogTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(f'file:{FIXTURE}?mode=ro', uri=True)

    def test_fixture_flag_and_all_gates_closed(self):
        self.assertEqual(self.db.execute("SELECT value FROM meta WHERE key='fixture'").fetchone()[0], '1')
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM gates WHERE enabled=1').fetchone()[0], 0)

    def test_fixture_carries_no_images(self):
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM images').fetchone()[0], 0)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM cards WHERE image_exact=1').fetchone()[0], 0)

    def test_canonical_ids_and_both_languages(self):
        langs = {r[0] for r in self.db.execute('SELECT DISTINCT language FROM sets')}
        self.assertEqual(langs, {'en', 'ja'})
        bad = self.db.execute("SELECT COUNT(*) FROM cards WHERE id != set_id || '/' || local_id").fetchone()[0]
        self.assertEqual(bad, 0)

    def test_every_set_has_a_release_date(self):
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM sets WHERE released NOT GLOB '[12][0-9][0-9][0-9]-*'").fetchone()[0], 0)

    def test_variants_unique_per_card(self):
        dup = self.db.execute('SELECT COUNT(*) FROM (SELECT card_id, id, COUNT(*) n FROM variants GROUP BY card_id, id HAVING n > 1)').fetchone()[0]
        self.assertEqual(dup, 0)

    def test_japanese_trigram_search(self):
        hits = self.db.execute("SELECT card_id FROM card_search WHERE card_search MATCH '\"リザード\"'").fetchall()
        self.assertTrue(hits)

    def test_enriched_tables_present_and_consistent(self):
        for t in ('cameos', 'card_links', 'distributions', 'artist_info', 'market_ids', 'vocab', 'set_info'):
            self.assertGreater(self.db.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0], 0, t)
        # every cameo and link points at a card in this catalog; cameo species exist
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM cameos m LEFT JOIN cards c ON c.id=m.card_id WHERE c.id IS NULL').fetchone()[0], 0)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM cameos m LEFT JOIN species s ON s.dex=m.dex WHERE s.dex IS NULL').fetchone()[0], 0)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM card_links l LEFT JOIN cards c ON c.id=l.other_id WHERE c.id IS NULL').fetchone()[0], 0)
        # the fixture never references image files
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM set_info WHERE logo_file IS NOT NULL OR symbol_file IS NOT NULL').fetchone()[0], 0)


class PackFormatTests(unittest.TestCase):
    def test_pack_round_trip(self):
        with tempfile.TemporaryDirectory() as t:
            t = pathlib.Path(t)
            root = t / 'root'; (root / 'pokemon_images_480' / 'images').mkdir(parents=True)
            img = b'\x00\x00\x00\x1cftypavif' + b'\x00' * 40
            (root / 'pokemon_images_480' / 'images' / 'abc.avif').write_bytes(img)
            cat = t / 'catalog.sqlite'
            db = sqlite3.connect(cat)
            db.executescript("CREATE TABLE meta(key, value); INSERT INTO meta VALUES('fixture','1');"
                             "CREATE TABLE images(image_id, file, source, sha256, bytes); CREATE TABLE species(dex, artwork);")
            db.execute('INSERT INTO images VALUES (?,?,?,?,?)', ('abc', 'images/ab/abc.avif', 'cardcorpus-img-480', hashlib.sha256(img).hexdigest(), len(img)))
            db.commit(); db.close()
            out = t / 'x.papack'
            subprocess.run([sys.executable, '-I', str(HERE / 'build_pack.py'), '--root', str(root), '--catalog', str(cat), '--out', str(out)], check=True)
            m = read_pack(out)
            self.assertEqual([e['path'] for e in m['entries']], ['catalog.sqlite', 'images/ab/abc.avif'])
            self.assertTrue(m['fixture'])

    def test_pack_includes_set_marks(self):
        with tempfile.TemporaryDirectory() as t:
            t = pathlib.Path(t)
            root = t / 'root'
            for kind in ('logo', 'symbol'):
                (root / 'pokemon_set_marks' / kind).mkdir(parents=True)
                (root / 'pokemon_set_marks' / kind / 'm1.avif').write_bytes(kind.encode())
            cat = t / 'catalog.sqlite'
            db = sqlite3.connect(cat)
            db.executescript("CREATE TABLE meta(key, value); INSERT INTO meta VALUES('fixture','0');"
                             "CREATE TABLE images(image_id, file, source, sha256, bytes); CREATE TABLE species(dex, artwork);"
                             "CREATE TABLE set_info(set_id, description, era_position, logo_file, symbol_file);"
                             "INSERT INTO set_info VALUES('s','',0,'marks/logo/m1.avif','marks/symbol/m1.avif');")
            db.commit(); db.close()
            out = t / 'x.papack'
            subprocess.run([sys.executable, '-I', str(HERE / 'build_pack.py'), '--root', str(root), '--catalog', str(cat), '--out', str(out)], check=True)
            self.assertEqual(sorted(e['path'] for e in read_pack(out)['entries']), ['catalog.sqlite', 'marks/logo/m1.avif', 'marks/symbol/m1.avif'])


class SplitPackTests(unittest.TestCase):
    """--part-size: numbered parts that together hold the pack, what the previous pack lacks in the first of them."""

    def test_parts_hold_every_file_once_and_the_catalog_names_them(self):
        with tempfile.TemporaryDirectory() as t:
            t = pathlib.Path(t)
            pics = t / 'root' / 'pokemon_images_hf960' / 'images'; pics.mkdir(parents=True)
            cat = t / 'catalog.sqlite'
            db = sqlite3.connect(cat)
            db.executescript("CREATE TABLE meta(key, value); INSERT INTO meta VALUES('fixture','0'); CREATE TABLE species(dex, artwork);"
                             "CREATE TABLE images(image_id PRIMARY KEY, file, source, sha256, bytes); CREATE TABLE sets(id, sort); INSERT INTO sets VALUES('s',1);"
                             "CREATE TABLE cards(id, set_id, sort); CREATE TABLE variants(card_id, image_id, image_exact, sort); INSERT INTO species VALUES(1, 'species/0001.png');")
            art = t / 'root' / 'PokemonAssets' / 'PokemonArtwork' / 'shared' / '0001'; art.mkdir(parents=True)
            (art / 'official.png').write_bytes(b'art' * 1000)
            scanner = t / 'scanner'; (scanner / 'a.mlpackage' / 'Data').mkdir(parents=True)
            for f in ('config.json', 'LICENSE-DINOv3.md', 'a.mlpackage/Data/weight.bin'):
                (scanner / f).write_text(f)
            for n in range(12):
                data = bytes([n]) * 300_000
                (pics / f'p{n}.avif').write_bytes(data)
                db.execute('INSERT INTO images VALUES (?,?,?,?,?)', (f'p{n}', f'images/p{n}.avif', 'cardcorpus-hf-960', hashlib.sha256(data).hexdigest(), len(data)))
                db.execute('INSERT INTO cards VALUES (?,?,?)', (f's/{n}', 's', n)); db.execute('INSERT INTO variants VALUES (?,?,1,0)', (f's/{n}', f'p{n}'))
            db.commit(); db.close()
            before = cat.read_bytes()
            size = 1_000_000
            build = [sys.executable, '-I', str(HERE / 'build_pack.py'), '--root', str(t / 'root'), '--catalog', str(cat), '--reserve', '0']
            subprocess.run(build + ['--out', str(t / 'x.papack'), '--part-size', str(size), '--scanner', str(scanner)], check=True)
            files = sorted(t.glob('x-*.papack'))
            packs = [read_pack(f) for f in files]
            self.assertEqual([f.name for f in files], [f'x-{n:02d}-of-{len(files):02d}.papack' for n in range(1, len(files) + 1)])
            self.assertTrue(all(f.stat().st_size <= size for f in files))
            self.assertEqual([(m['format'], m['part'], m['parts']) for m in packs], [(3, n, len(files)) for n in range(1, len(files) + 1)])
            self.assertEqual(len({m['catalog_sha256'] for m in packs}), 1)
            self.assertEqual(packs[0]['entries'][0]['path'], 'catalog.sqlite')
            held = {e['path']: m['part'] for m in packs for e in m['entries']}
            self.assertEqual(sum(len(m['entries']) for m in packs), 17); self.assertEqual(len(held), 17)
            with open(files[0], 'rb') as f:   # the packed catalog says where every file is
                f.seek(8); n = struct.unpack('<Q', f.read(8))[0]; f.seek(16 + n)
                (t / 'packed.sqlite').write_bytes(f.read(packs[0]['entries'][0]['size']))
            rows = sqlite3.connect(t / 'packed.sqlite').execute('SELECT file, part FROM images UNION SELECT file, part FROM pack_files').fetchall()
            self.assertEqual(dict(rows), {k: v for k, v in held.items() if k != 'catalog.sqlite'})
            self.assertIn('scanner/a.mlpackage/Data/weight.bin', held)

            # The next pack: two pictures changed. They and nothing else of size go first; what the old pack has comes after.
            db = sqlite3.connect(cat)
            for n in (3, 10):
                data = bytes([n + 100]) * 300_000
                (pics / f'p{n}.avif').write_bytes(data)
                db.execute('UPDATE images SET sha256=? WHERE image_id=?', (hashlib.sha256(data).hexdigest(), f'p{n}'))
            db.commit(); db.close(); before = cat.read_bytes()
            out = subprocess.run(build + ['--out', str(t / 'y.papack'), '--part-size', str(size), '--scanner', str(scanner), '--since', *map(str, files)],
                                 check=True, capture_output=True, text=True).stdout
            self.assertIn('needs parts 1 to 1\n', out)
            first = [e['path'] for e in read_pack(sorted(t.glob('y-*.papack'))[0])['entries']]
            self.assertEqual(first, ['catalog.sqlite', 'images/p3.avif', 'images/p10.avif'], 'nothing the app already has')
            every = [e['path'] for f in sorted(t.glob('y-*.papack')) for e in read_pack(f)['entries']]
            self.assertEqual(len(every), len(set(every)))
            subprocess.run(build + ['--out', str(t / 'z.papack'), '--part-size', str(size), '--scanner', str(scanner), '--only-new', '--since', *map(str, files)],
                           check=True, capture_output=True)
            update = sorted(t.glob('z-*.papack'))
            self.assertEqual([f.name for f in update], [f.name.replace('y-', 'z-') for f in sorted(t.glob('y-*.papack'))[:1]])
            self.assertEqual([e['path'] for e in read_pack(update[0])['entries']], first)
            self.assertEqual(cat.read_bytes(), before, 'the source catalog is left alone')


if __name__ == '__main__':
    unittest.main()
