#!/usr/bin/env python3
"""Which parts of the simulator tests a run needs. Every part costs a Mac for about an hour.

    EVENT=pull_request MESSAGE="…" PARTS="" python3 scripts/ci_parts.py        (.github/workflows/screenshots.yml)

Everything runs on main, by hand, and for a commit that is offered as a preview. A commit marked [no preview] is unfinished: it gets
"checks" (the unit tests, the UI tests on the fixture and the pack installs) and the parts it names, as in [test: lists walk].
"""
import json, os, re, sys

USUAL = ('checks', 'lists', 'binders', 'artwork')
OPTIMISED = ('photos', 'walk')          # built as for a phone: such code can behave differently


def parts(event, message='', asked=''):
    every = USUAL + OPTIMISED
    if event == 'workflow_dispatch' and asked.strip() not in ('', 'all'):
        want = re.split(r'[,\s]+', asked.strip())
    elif event == 'pull_request' and '[no preview]' in message:
        want = ['checks'] + [p for names in re.findall(r'\[test:([^\]]*)\]', message) for p in re.split(r'[,\s]+', names.strip()) if p]
        if 'all' in want: want = every
    else:
        want = every
    unknown = sorted(set(want) - set(every))
    if unknown: raise SystemExit(f"No such part: {', '.join(unknown)}. There are: {', '.join(every)}")
    return [p for p in USUAL if p in want], [p for p in OPTIMISED if p in want]


if __name__ == '__main__':
    usual, optimised = parts(os.environ['EVENT'], os.environ.get('MESSAGE', ''), os.environ.get('PARTS', ''))
    print('usual=' + json.dumps(usual))
    print('optimised=' + json.dumps(optimised))
    print('Parts of this run: ' + ', '.join(usual + optimised), file=sys.stderr)
