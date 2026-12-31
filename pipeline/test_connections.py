"""The connecting cards: every record of the research is accounted for, and the corrections it asks for hold."""
import json, pathlib, sqlite3, sys, tempfile, unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import build_connections as bc


class Connections(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.groups = json.loads(bc.OUT.read_text()); cls.by = {g['id']: g for g in cls.groups}; cls.made = bc.decisions(); cls.records = bc.intake()

    def test_every_record_is_accounted_for(self):
        self.assertEqual(len(self.records), 429)
        self.assertEqual(bc.check(self.groups), [])

    def test_a_missing_or_doubled_group_is_noticed(self):
        self.assertTrue(bc.check(self.groups[1:]))
        self.assertTrue(bc.check(self.groups + [dict(self.groups[0], id='X999')]))

    def test_the_report_is_up_to_date(self): self.assertEqual(bc.REPORT.read_text(), bc.report(self.groups))
    def test_the_file_is_written_the_same_way(self): self.assertEqual(bc.OUT.read_text(), bc.written(self.groups))

    def test_unproven_ones_stay_out(self):
        for k, d in self.made.items():
            if d['kind'] in bc.CLOSED: self.assertNotIn(k, self.by)

    def test_corrections_of_the_research_hold(self):
        self.assertEqual(self.by['C031']['en'], [['english/ex-crystal-guardians/45', 'english/ex-crystal-guardians/34']])
        for key, en, ja in (('N140A', 198, 200), ('N140B', 199, 201), ('N140C', 200, 202)):
            self.assertTrue(self.by[key]['en'][0][2].endswith(f'/{en}')); self.assertTrue(self.by[key]['ja'][0][2].endswith(f'/{ja}'))
        self.assertNotEqual(self.by['N148']['en'], self.by['N140B']['en'])
        self.assertEqual(sum(len(r) for r in self.by['C078']['en']), 6)      # Yanma isn't a seventh tile
        triptychs = [self.by[f'C{n:03}'] for n in range(83, 92)]              # nine pictures of three, not one of 27
        self.assertTrue(all([len(r) for r in g['en']] == [3] for g in triptychs))
        city = self.by['C098']
        self.assertEqual((sum(map(len, city['ja'])), city['marks']), (8, ['parts']))
        for k in ('V005', 'V006'): self.assertEqual([len(r) for r in self.by[k]['en']], [2, 2])
        self.assertNotEqual(self.by['V005']['en'], self.by['V006']['en'])

    def test_building_twice_gives_the_same(self):
        with tempfile.TemporaryDirectory() as d:
            db = sqlite3.connect(f'{d}/c.sqlite'); db.execute('CREATE TABLE cards(id, painting_id, language, image_exact, released_sort, set_id)')
            ids = {c for x in self.made.values() for r in x['rows'] for c in r}
            for c in sorted(ids): db.execute('INSERT INTO cards VALUES(?,?,?,1,?,?)', (c, 'p' + c, 'ja' if c.startswith('japanese/') else 'en', '2000', c.rsplit('/', 1)[0]))
            # One painting in both languages, twice in Japanese: the set that has more of the group wins.
            for c, p in (('japanese/one/1', 'english/supreme-victors/148'), ('japanese/two/1', 'english/supreme-victors/148'), ('japanese/two/2', 'english/supreme-victors/150'),
                         ('japanese/two/3', 'english/supreme-victors/149')): db.execute('INSERT INTO cards VALUES(?,?,?,1,?,?)', (c, 'p' + p, 'ja', '1999', c.rsplit('/', 1)[0]))
            db.commit(); db.close()
            one, two = bc.build(f'{d}/c.sqlite'), bc.build(f'{d}/c.sqlite')
            self.assertEqual(one, two); self.assertEqual(bc.check(one), [])
            self.assertEqual(next(g for g in one if g['id'] == 'C001')['ja'], [['japanese/two/1', 'japanese/two/2', 'japanese/two/3']])


if __name__ == '__main__': unittest.main()
