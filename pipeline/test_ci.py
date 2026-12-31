"""What decides how much a push costs, and what may be published, and which releases stay (scripts/ci_parts.py, tested.py, prune_releases.py)."""
import os, pathlib, re, subprocess, sys, tempfile, unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from ci_parts import FLOWS, OPTIMISED, PAGES, USUAL, parts  # noqa: E402
from prune_releases import outdated  # noqa: E402
from tested import mark, passed, sentence  # noqa: E402

ALL = (list(USUAL), list(OPTIMISED))


class Parts(unittest.TestCase):
    def test_everything_unless_marked_unfinished(self):
        self.assertEqual(parts('push', 'Merge [no preview]'), ALL)     # main is always tested whole
        self.assertEqual(parts('pull_request', 'Fix the bar'), ALL)
        self.assertEqual(parts('workflow_dispatch', '', 'all'), ALL)

    def test_unfinished_work_gets_the_checks_and_what_it_names(self):
        self.assertEqual(parts('pull_request', 'Try [no preview]'), (['checks'], []))
        self.assertEqual(parts('pull_request', 'Try [no preview]\n\n[test: walk, lists]'), (['lists'], ['walk']))
        self.assertEqual(parts('pull_request', 'Try [no preview] [test: all]'), ALL)

    def test_unfinished_work_gets_the_parts_of_the_pages_it_changes(self):
        def of(*files): return parts('pull_request', 'Try [no preview]', files=files)
        self.assertEqual(of('PocketArchive/Lists/ListsViews.swift', 'README.md'), (['checks', 'lists'], []))
        self.assertEqual(of('PocketArchiveUITests/AuditTests.swift', 'PocketArchive/Binder/Spread.swift'), (['checks', 'binders'], ['walk']))
        self.assertEqual(of('PocketArchive/Design/Theme.swift'), (['checks'], []))
        self.assertEqual(of('README.md', 'pipeline/scenes.py', '.github/workflows/scanner.yml'), ([], []))
        self.assertEqual(of('.github/workflows/simulator-part.yml'), (['checks'], []))
        self.assertEqual(parts('pull_request', '[no preview] [test: walk]', files=['PocketArchive/Lists/ListsViews.swift']), ([], ['walk']))
        self.assertEqual(parts('pull_request', 'Done', files=['README.md']), ALL)

    def test_every_flow_and_folder_exists(self):
        root = pathlib.Path(__file__).resolve().parent.parent
        part = (root / '.github/workflows/simulator-part.yml').read_text()
        for name in FLOWS: self.assertTrue((root / 'PocketArchiveUITests' / f'{name}.swift').exists(), name)
        ran = {name: p for p, names in re.findall(r'(\w+)\) TESTS="([^"]*)"', part) for name in names.split()}
        self.assertEqual(ran, FLOWS, 'what a part runs, and what makes it run')
        for folder in PAGES: self.assertTrue((root / folder).is_dir(), folder)

    def test_a_misspelt_part_is_an_error(self):
        with self.assertRaises(SystemExit): parts('pull_request', '[no preview] [test: list]')

    def test_by_hand(self):
        self.assertEqual(parts('workflow_dispatch', '', 'binders'), (['binders'], []))


    def test_what_passed_for_the_same_files_is_not_run_again(self):
        self.assertEqual(parts('push', 'Merge', passed=ALL[0] + ALL[1]), ([], []))
        self.assertEqual(parts('push', 'Merge', passed=['lists', 'walk']), (['checks', 'binders', 'artwork'], ['photos']))
        self.assertEqual(parts('pull_request', '[no preview]', passed=['checks']), ([], []))
        self.assertEqual(parts('workflow_dispatch', '', 'all', passed=['checks']), ALL)             # asked for by hand
        self.assertEqual(parts('workflow_dispatch', '', '', passed=['checks'])[0][0], 'lists')      # a build of main started by hand


class Tested(unittest.TestCase):
    TREE, OTHER = 'a' * 40, 'b' * 40

    def left(self, *marks, home=1, here=1):
        there = [{'name': m, 'workflow_run': {'repository_id': here, 'head_repository_id': home}} for m in marks]
        return lambda name: [a for a in there if a['name'] == name]

    def test_every_part_has_to_pass_for_exactly_these_files(self):
        every = ALL[0] + ALL[1]
        self.assertEqual(passed(self.TREE, self.left(*[mark(p, self.TREE) for p in every])), every)
        self.assertEqual(passed(self.TREE, self.left(*[mark(p, self.OTHER) for p in every])), [])
        self.assertEqual(passed(self.TREE, self.left(mark('walk', self.TREE), mark('checks', self.TREE), mark('lists', self.OTHER))), ['checks', 'walk'])
        self.assertEqual(passed(self.TREE, lambda name: []), [])

    def test_a_fork_cannot_say_it_passed(self):
        marks = [mark(p, self.TREE) for p in ALL[0] + ALL[1]]
        self.assertEqual(passed(self.TREE, self.left(*marks, home=2)), [])
        self.assertEqual(passed(self.TREE, self.left(*marks, home=None)), [])     # a fork that is gone
        self.assertEqual(passed(self.TREE, lambda name: [{'name': name}]), [])
        self.assertEqual(passed(self.TREE, lambda name: [{'name': name + 'x', 'workflow_run': {'repository_id': 1, 'head_repository_id': 1}}]), [])

    def test_the_notes_say_what_is_true(self):
        self.assertEqual(sentence(ALL[0] + ALL[1]), 'All simulator tests passed for exactly these files.')
        self.assertIn('NOT FINISHED', sentence(['checks'])); self.assertIn('checks passed; lists, binders, artwork, photos, walk didn', sentence(['checks']))
        self.assertNotIn('passed', sentence([]))

    def test_the_script_lets_nothing_else_through(self):
        root = pathlib.Path(__file__).resolve().parent.parent
        with tempfile.TemporaryDirectory() as d:
            # Stands in for GitHub: every part has left its mark but the one named in MISSING.
            gh = pathlib.Path(d) / 'gh'
            gh.write_text(f"#!{sys.executable}\n" + """import json, os, sys
if os.environ['ANSWER'] == 'none': sys.exit(1)
name = next(a[5:] for a in sys.argv if a.startswith('name='))
missing = os.environ['MISSING'] and os.environ['MISSING'] in name
print(json.dumps({'artifacts': [] if missing else [{'name': name, 'workflow_run': {'repository_id': 1, 'head_repository_id': 1}}]}))
""")
            gh.chmod(0o755)
            # Without the waits between its tries.
            code = "import runpy, sys, time; time.sleep = lambda s: None; sys.argv = ['tested.py'] + sys.argv[1:]; runpy.run_path('scripts/tested.py', run_name='__main__')"
            def run(*args, **env): return subprocess.run([sys.executable, '-c', code, *args], cwd=root, capture_output=True, text=True,
                                                         env={**os.environ, 'PATH': f"{d}:{os.environ['PATH']}", 'GITHUB_REPOSITORY': 'a/b', 'MISSING': '', 'ANSWER': 'yes', **env})
            self.assertEqual((run('--all').returncode, run('--all').stdout.strip()), (0, sentence(ALL[0] + ALL[1])))
            self.assertEqual(run('--all', MISSING='photos').returncode, 1); self.assertIn('photos didn', run('--all', MISSING='photos').stdout)
            self.assertEqual(run(MISSING='photos').returncode, 0)                 # a preview only says so
            self.assertNotEqual(run('--all', ANSWER='none').returncode, 0)        # GitHub doesn't answer

    def test_a_part_leaves_its_mark_only_at_the_very_end(self):
        part = (pathlib.Path(__file__).resolve().parent.parent / '.github/workflows/simulator-part.yml').read_text()
        steps = part[part.index('- name: Result of every part'):].split('\n      - ')
        self.assertEqual([s.split('\n')[0].removeprefix('- ') for s in steps],
                         ['name: ' + n for n in ('Result of every part', 'Leave a mark that this part passed for exactly these files', 'Upload the mark')])
        self.assertNotIn('continue-on-error', ''.join(steps))
        for s in steps[1:]: self.assertNotIn('always()', s); self.assertNotIn('cancelled()', s)
        self.assertEqual(part.count(mark('${{ inputs.part }}', '${{ steps.mark.outputs.tree }}')), 1)

    def test_what_jobs_hand_each_other_gets_a_second_try(self):
        home = pathlib.Path(__file__).resolve().parent.parent / '.github'
        for f in [*home.glob('workflows/*.yml'), home / 'actions/build-for-tests/action.yml']:
            self.assertNotIn('actions/download-artifact', f.read_text(), f.name)
        for name in ('fetch', 'keep'):   # the first may fail, the last may not
            tries = (home / f'actions/{name}/action.yml').read_text().split('load-artifact@')
            self.assertEqual(len(tries), 3); self.assertIn('continue-on-error', tries[0]); self.assertNotIn('continue-on-error', tries[1] + tries[2])

    def test_main_publishes_only_through_it(self):
        flow = (pathlib.Path(__file__).resolve().parent.parent / '.github/workflows/build-ipa.yml').read_text()
        before, publish = flow.split('\n  publish:\n')
        self.assertNotIn('gh release', before); self.assertIn('uses: ./.github/workflows/screenshots.yml', before)
        self.assertIn('needs: [build, tests]', publish); self.assertIn('--target "$GITHUB_SHA"', publish)
        self.assertLess(publish.index("scripts/tested.py ${{ github.ref == 'refs/heads/main' && '--all' || '' }}"), publish.index('gh release create'))


class Releases(unittest.TestCase):
    def test_newest_stay_by_number(self):
        tags = [f'pocket-archive-build-{n}' for n in (2, 9, 10, 17, 100)] + ['screens-3', 'main-screens', 'pr-1-screens', 'pr-2-screens', 'v1.0', 'pocket-archive-preview-5']
        tags += [f'pocket-archive-preview-{n}' for n in (77, 81, 86, 90, 91)]
        self.assertEqual(sorted(outdated(tags, {2})), ['pocket-archive-build-2', 'pocket-archive-build-9', 'pocket-archive-preview-5', 'pr-1-screens', 'screens-3'])


if __name__ == '__main__':
    unittest.main()
