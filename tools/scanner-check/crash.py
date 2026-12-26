#!/usr/bin/env python3
"""Says where a Mac's crash report (.ips) puts the crash.

    python3 tools/scanner-check/crash.py <report.ips>
"""
import json, sys

with open(sys.argv[1]) as f:
    f.readline()   # a short summary, on a line of its own
    r = json.load(f)
print('CRASH', r.get('exception'), r.get('termination'))
for image, said in (r.get('asi') or {}).items():
    print('CRASH', image, said)
images = r.get('usedImages', [])
for t in r.get('threads', []):
    if t.get('triggered'):
        for i, f in enumerate(t['frames'][:40]):
            where = f"{f['sourceFile']}:{f.get('sourceLine')}" if 'sourceFile' in f else ''
            print('CRASH', i, images[f['imageIndex']].get('name'), f.get('symbol', hex(f['imageOffset'])), where)
