"""When scripts/ui_tests.sh may run the tests a second time: only when not one has begun."""
import os, pathlib, stat, subprocess, tempfile, unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / 'scripts' / 'ui_tests.sh'
NO_ANSWER = 'The test runner failed to initialize for UI testing. (Timed out waiting for AX loaded notification)'
BEGUN = "Test Case '-[A b]' started."


class SecondTry(unittest.TestCase):
    def tries(self, *runs):
        """Each run is (what xcodebuild prints, its exit code). Returns how often it was started and the script's exit code."""
        with tempfile.TemporaryDirectory() as d:
            d = pathlib.Path(d)
            for i, (text, code) in enumerate(runs, 1):
                (d / f'{i}.txt').write_text(text + '\n'); (d / f'{i}.code').write_text(str(code))
            stub = d / 'xcodebuild'
            stub.write_text(f'#!/bin/bash\nn=$(($(cat {d}/n 2>/dev/null || echo 0) + 1)); echo $n > {d}/n\ncat {d}/$n.txt; exit $(cat {d}/$n.code)\n')
            (d / 'xcrun').write_text('#!/bin/bash\n')
            for f in (stub, d / 'xcrun'): f.chmod(f.stat().st_mode | stat.S_IXUSR)
            env = {k: v for k, v in os.environ.items() if k not in ('KEEP_APP', 'STANDSTILLS')} | {'PATH': f"{d}:{os.environ['PATH']}"}
            done = subprocess.run(['bash', str(SCRIPT), 'udid', 'r.xcresult', 'log.txt'], cwd=d, env=env, capture_output=True, timeout=60)
            return int((d / 'n').read_text()), done.returncode

    def test_when_the_simulator_did_not_answer(self):
        self.assertEqual(self.tries((NO_ANSWER, 65), (BEGUN, 0)), (2, 0))

    def test_only_once(self):
        self.assertEqual(self.tries((NO_ANSWER, 65), (NO_ANSWER, 65), (BEGUN, 0)), (2, 65))

    def test_never_after_a_test_has_begun(self):
        self.assertEqual(self.tries((BEGUN + '\n' + NO_ANSWER, 65), (BEGUN, 0)), (1, 65))
        self.assertEqual(self.tries((BEGUN, 65), (BEGUN, 0)), (1, 65))

    def test_not_for_other_errors(self):
        self.assertEqual(self.tries(('error: no such scheme', 70), (BEGUN, 0)), (1, 70))


if __name__ == '__main__':
    unittest.main()
