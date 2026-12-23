#!/usr/bin/env python3
"""Fetch EN/JA set logos and set symbols (single pictures, as the CardCorpus guide asks) into
pokemon_set_marks/{logo,symbol}/<picture id>.avif. Resumable; verifies each file is AVIF.

    python -I pipeline/fetch_set_marks.py --root "<Pocket Archiveq>"
"""
import argparse, csv, json, pathlib, sys, time, urllib.request

URL = 'https://img.cardcorpus.com/s1/{w}/{id}.avif'


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--root', required=True, type=pathlib.Path); a = ap.parse_args()
    cache = a.root / 'PokemonStrictWork' / 'cache'
    out = a.root / 'pokemon_set_marks'
    want = []
    for cat in ('english', 'japanese'):
        for s in json.loads((cache / 'sets' / f'{cat}.json').read_bytes())['sets']:
            for kind, w in (('logo', 960), ('symbol', 480)):
                if s.get(kind):
                    want.append((kind, w, s[kind], s['id']))
    log = (out / 'fetch.csv'); out.mkdir(exist_ok=True)
    new = not log.exists()
    with log.open('a', newline='', encoding='utf-8') as lf:
        wr = csv.writer(lf)
        if new: wr.writerow(['kind', 'picture_id', 'set_id', 'status'])
        for kind, w, pid, sid in want:
            dest = out / kind / f'{pid}.avif'
            if dest.exists(): continue
            dest.parent.mkdir(exist_ok=True)
            try:
                req = urllib.request.Request(URL.format(w=w, id=pid), headers={'User-Agent': 'pocket-archive-builder'})
                data = urllib.request.urlopen(req, timeout=30).read()
                if data[4:12] not in (b'ftypavif', b'ftypavis'): raise ValueError('not avif')
                dest.write_bytes(data); wr.writerow([kind, pid, sid, 'ok'])
            except Exception as e:
                wr.writerow([kind, pid, sid, f'failed: {e}'])
            time.sleep(0.15)
    print(len(want), 'wanted;', sum(1 for _ in out.glob('*/*.avif')), 'present')


if __name__ == '__main__':
    sys.exit(main())
