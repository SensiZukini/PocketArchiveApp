#!/usr/bin/env python3
"""Which parts of the simulator tests a run needs. Every part costs a Mac for about an hour.

    EVENT=pull_request MESSAGE="…" PARTS="" python3 scripts/ci_parts.py        (.github/workflows/screenshots.yml)

Everything runs on main, by hand, and for a commit that is offered as a preview. A commit marked [no preview] is unfinished: it gets
"checks" (the unit tests, the UI tests on the fixture and the pack installs) and the parts that walk through the pages it changes, or
instead of those the parts it names, as in [test: lists walk]. When nothing of the app or its tests has changed, it gets none.
"""
import json, os, re, sys

USUAL = ('checks', 'lists', 'binders', 'artwork')
OPTIMISED = ('photos', 'walk')          # built as for a phone: such code can behave differently

# Which part walks through the pages of a folder. Everything else in the app is shared by all pages: that is for the full run.
PAGES = {'PocketArchive/Binder/': 'binders', 'PocketArchive/Lists/': 'lists', 'PocketArchive/Collection/': 'lists', 'PocketArchive/Import/': 'lists',
         'PocketArchive/Discover/': 'artwork', 'PocketArchive/Card/': 'artwork'}
FLOWS = {'ListFlowTests': 'lists', 'PortfolioFlowTests': 'lists', 'OwnTouchTests': 'lists', 'BinderFlowTests': 'binders', 'PageTopTests': 'artwork',
         'ArtworkFlowTests': 'artwork', 'ViewerTests': 'artwork', 'DemoTour': 'photos', 'AuditTests': 'walk'}
# What can't change the app or its tests.
ELSEWHERE = re.compile(r'.*\.md$|docs/|pipeline/|tools/|\.github/(?!workflows/s(creenshots|imulator-part)|actions/)|scripts/(ci_parts|prune_releases|check_repo)\.py$|LICENSE$')


def needed(files):
    """The parts for these changed files."""
    if files and all(ELSEWHERE.match(f) for f in files): return []
    want = {'checks'}
    for f in files:
        want |= {part for folder, part in PAGES.items() if f.startswith(folder)}
        if f.startswith('PocketArchiveUITests/'): want |= {FLOWS[n] for n in [f.split('/')[-1].removesuffix('.swift')] if n in FLOWS}
    return sorted(want)


def parts(event, message='', asked='', files=()):
    every = USUAL + OPTIMISED
    if event == 'workflow_dispatch' and asked.strip() not in ('', 'all'):
        want = re.split(r'[,\s]+', asked.strip())
    elif event == 'pull_request' and '[no preview]' in message:
        named = [p for names in re.findall(r'\[test:([^\]]*)\]', message) for p in re.split(r'[,\s]+', names.strip()) if p]
        want = ['checks'] + named if named else needed(list(files))
        if 'all' in want: want = every
    else:
        want = every
    unknown = sorted(set(want) - set(every))
    if unknown: raise SystemExit(f"No such part: {', '.join(unknown)}. There are: {', '.join(every)}")
    return [p for p in USUAL if p in want], [p for p in OPTIMISED if p in want]


if __name__ == '__main__':
    usual, optimised = parts(os.environ['EVENT'], os.environ.get('MESSAGE', ''), os.environ.get('PARTS', ''), os.environ.get('FILES', '').split('\n') if os.environ.get('FILES') else ())
    print('usual=' + json.dumps(usual))
    print('optimised=' + json.dumps(optimised))
    print('Parts of this run: ' + ', '.join(usual + optimised), file=sys.stderr)
