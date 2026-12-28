"""What decides how much a push costs, and which releases stay (scripts/ci_parts.py, scripts/prune_releases.py)."""
import pathlib, sys, unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from ci_parts import FLOWS, OPTIMISED, PAGES, USUAL, parts  # noqa: E402
from prune_releases import outdated  # noqa: E402

ALL = (list(USUAL), list(OPTIMISED))


class Parts(unittest.TestCase):
    def test_everything_unless_marked_unfinished(self):
        self.assertEqual(parts('push', 'Merge [no preview]'), ALL)     # main is always tested whole
        self.assertEqual(parts('pull_request', 'Fix the bar'), ALL)
        self.assertEqual(parts('workflow_dispatch', '', 'all'), ALL)

    def test_unfinished_work_gets_the_checks_and_what_it_names(self):
        self.assertEqual(parts('pull_request', 'Try [no preview]'), (['checks'], []))
        self.assertEqual(parts('pull_request', 'Try [no preview]\n\n[test: walk, lists]'), (['checks', 'lists'], ['walk']))
        self.assertEqual(parts('pull_request', 'Try [no preview] [test: all]'), ALL)

    def test_unfinished_work_gets_the_parts_of_the_pages_it_changes(self):
        def of(*files): return parts('pull_request', 'Try [no preview]', files=files)
        self.assertEqual(of('PocketArchive/Lists/ListsViews.swift', 'README.md'), (['checks', 'lists'], []))
        self.assertEqual(of('PocketArchiveUITests/AuditTests.swift', 'PocketArchive/Binder/Spread.swift'), (['checks', 'binders'], ['walk']))
        self.assertEqual(of('PocketArchive/Design/Theme.swift'), (['checks'], []))
        self.assertEqual(of('README.md', 'pipeline/scenes.py', '.github/workflows/scanner.yml'), ([], []))
        self.assertEqual(of('.github/workflows/simulator-part.yml'), (['checks'], []))
        self.assertEqual(parts('pull_request', '[no preview] [test: walk]', files=['PocketArchive/Lists/ListsViews.swift']), (['checks'], ['walk']))
        self.assertEqual(parts('pull_request', 'Done', files=['README.md']), ALL)

    def test_every_flow_and_folder_exists(self):
        root = pathlib.Path(__file__).resolve().parent.parent
        part = (root / '.github/workflows/simulator-part.yml').read_text()
        for name in FLOWS: self.assertTrue((root / 'PocketArchiveUITests' / f'{name}.swift').exists(), name); self.assertIn(name, part)
        for folder in PAGES: self.assertTrue((root / folder).is_dir(), folder)

    def test_a_misspelt_part_is_an_error(self):
        with self.assertRaises(SystemExit): parts('pull_request', '[no preview] [test: list]')

    def test_by_hand(self):
        self.assertEqual(parts('workflow_dispatch', '', 'binders'), (['binders'], []))


class Releases(unittest.TestCase):
    def test_newest_stay_by_number(self):
        tags = [f'pocket-archive-build-{n}' for n in (2, 9, 10, 17, 100)] + ['screens-3', 'main-screens', 'pr-1-screens', 'pr-2-screens', 'v1.0', 'pocket-archive-preview-5']
        tags += [f'pocket-archive-preview-{n}' for n in (77, 81, 86, 90)]
        self.assertEqual(sorted(outdated(tags, {2})), ['pocket-archive-build-2', 'pocket-archive-build-9', 'pocket-archive-preview-5', 'pr-1-screens', 'screens-3'])


if __name__ == '__main__':
    unittest.main()
