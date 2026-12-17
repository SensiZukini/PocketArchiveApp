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


if __name__ == '__main__':
    unittest.main()
