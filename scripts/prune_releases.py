#!/usr/bin/env python3
"""Keeps the releases page short: the newest builds and previews, and screenshots only of main and of open pull requests.

    GITHUB_REPOSITORY=owner/name python3 scripts/prune_releases.py [--delete]

Without --delete it only says what it would do. A release goes together with its tag; the commits stay. Releases whose names it
doesn't know are never touched.
"""
import json, os, re, subprocess, sys

KEEP = {'pocket-archive-build-': 3, 'pocket-archive-preview-': 4}


def outdated(tags, open_pulls):
    """The tags of the releases to remove."""
    gone = []
    for prefix, keep in KEEP.items():
        numbers = sorted((int(t[len(prefix):]) for t in tags if re.fullmatch(re.escape(prefix) + r'\d+', t)), reverse=True)
        gone += [f'{prefix}{n}' for n in numbers[keep:]]
    gone += [t for t in tags if re.fullmatch(r'screens-\d+', t)]          # replaced by the one release "main-screens"
    gone += [t for t in tags if (m := re.fullmatch(r'pr-(\d+)-screens', t)) and int(m[1]) not in open_pulls]
    return gone


def ask(path):
    out, page = [], 1
    while True:
        got = json.loads(subprocess.run(['gh', 'api', f'{path}per_page=100&page={page}'], capture_output=True, text=True, check=True).stdout)
        out += got; page += 1
        if len(got) < 100: return out


if __name__ == '__main__':
    repo = f"repos/{os.environ['GITHUB_REPOSITORY']}"
    releases = {r['tag_name']: r['id'] for r in ask(f'{repo}/releases?')}
    gone = outdated(list(releases), {p['number'] for p in ask(f'{repo}/pulls?state=open&')})
    print(f'{len(releases)} releases, {len(gone)} outdated')
    for tag in gone:
        print(('Removing ' if '--delete' in sys.argv else 'Would remove ') + tag)
        if '--delete' in sys.argv:
            subprocess.run(['gh', 'api', '-X', 'DELETE', f'{repo}/releases/{releases[tag]}'], check=True)
            subprocess.run(['gh', 'api', '-X', 'DELETE', f'{repo}/git/refs/tags/{tag}'], check=True)
