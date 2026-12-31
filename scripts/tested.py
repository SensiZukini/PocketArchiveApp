#!/usr/bin/env python3
"""Which parts of the simulator tests passed for exactly the files that are checked out.

    GITHUB_REPOSITORY=owner/name python3 scripts/tested.py            says it in a sentence, for the notes of a release
    GITHUB_REPOSITORY=owner/name python3 scripts/tested.py --all      and fails unless every part passed: main publishes nothing else

A part that passes leaves an artifact named after itself and the git tree it was tested on (simulator-part.yml). A tree is the files
and nothing else, so what passed in a pull request counts on main after the merge, as long as the merge changed none of them. A part
that failed, was cancelled, never got a Mac or is still running has left nothing.
"""
import json, os, pathlib, subprocess, sys, time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from ci_parts import OPTIMISED, USUAL  # noqa: E402


def mark(part, tree): return f'passed-{part}-{tree}'


def counts(artifact, name):
    """Only what this repository's own branches left. A fork can write into its artifacts whatever it likes."""
    run = artifact.get('workflow_run') or {}
    return artifact.get('name') == name and run.get('repository_id') is not None and run.get('repository_id') == run.get('head_repository_id')


def passed(tree, ask):
    """The parts that passed for this tree. `ask` returns the artifacts of a name."""
    return [p for p in USUAL + OPTIMISED if any(counts(a, mark(p, tree)) for a in ask(mark(p, tree)))]


def sentence(done):
    left = [p for p in USUAL + OPTIMISED if p not in done]
    if not left: return 'All simulator tests passed for exactly these files.'
    return 'SIMULATOR TESTS NOT FINISHED for these files: ' + (f"{', '.join(done)} passed; " if done else '') + f"{', '.join(left)} didn't, or not yet."


def ask_github(name):
    out = subprocess.run(['gh', 'api', '-X', 'GET', f"repos/{os.environ['GITHUB_REPOSITORY']}/actions/artifacts", '-f', f'name={name}', '-F', 'per_page=100'],
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out)['artifacts']


def checked_out(): return subprocess.run(['git', 'rev-parse', 'HEAD^{tree}'], capture_output=True, text=True, check=True).stdout.strip()


if __name__ == '__main__':
    every = '--all' in sys.argv
    for wait in (0, 20, 40) if every else (0,):   # what was left a moment ago may not be listed yet
        time.sleep(wait)
        done = passed(checked_out(), ask_github)
        if len(done) == len(USUAL + OPTIMISED): break
    print(sentence(done))
    if every and len(done) < len(USUAL + OPTIMISED):
        print('::error::Nothing was published. Once "Re-run failed jobs" has brought the missing parts through, this build is published by itself.', file=sys.stderr)
        sys.exit(1)
