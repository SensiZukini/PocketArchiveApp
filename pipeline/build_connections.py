#!/usr/bin/env python3
"""Make the app's list of connecting cards from the research intake and the decisions about it.

    python3 pipeline/build_connections.py --catalog catalog.sqlite

`connections/intake.json` is the research list as it came, every record with its sources and notes. `connections/decisions.txt` says what
became of each: the section and the exact cards, or why it isn't in the app. This script finds the same illustrations in the other
language (the catalog knows which cards carry one painting) and writes `PocketArchive/Resources/connections.json` and the report
`docs/CONNECTING_CARDS.md`. Running it again gives the same files. Without --catalog it only checks what is there."""
import argparse, collections, json, pathlib, sqlite3, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
HERE = ROOT / 'pipeline/connections'
OUT, REPORT = ROOT / 'PocketArchive/Resources/connections.json', ROOT / 'docs/CONNECTING_CARDS.md'
SECTIONS = {'panorama': 'Panoramas and pairs', 'mosaic': 'Big mosaics', 'scene': 'Shared scenes', 'story': 'Evolutions and stories', 'callback': 'Callbacks',
            'theme': 'Matching artwork', 'legend': 'LEGEND', 'vunion': 'V-UNION'}
CLOSED = {'review': 'Waiting for review', 'merged': 'Merged into another group', 'rejected': 'Rejected'}
MARKS = {'joined', 'laid', 'parts', 'mosaic'}


def decisions():
    out = {}
    for line in (HERE / 'decisions.txt').read_text().splitlines():
        if not line.strip() or line.startswith('#'): continue
        key, kind, cards, title, text = [p.strip() for p in line.split(' | ')]
        if key in out: raise SystemExit(f'{key} is decided twice')
        kind, *marks = kind.split('+')
        if kind not in SECTIONS and kind not in CLOSED or set(marks) - MARKS: raise SystemExit(f'{key}: unknown section {kind} {marks}')
        rows = [r.split(',') for r in cards.split(' / ')] if cards != '-' else []
        if bool(rows) != (kind in SECTIONS): raise SystemExit(f'{key}: cards and section do not fit')
        out[key] = dict(kind=kind, marks=marks, rows=rows, title=title, text=text)
    return out


def intake(): return {r['id']: r for r in json.loads((HERE / 'intake.json').read_text())}


def in_language(rows, lang, cards, paintings):
    """The same pictures as cards of one language, from as few sets as possible, or None when one of them has no card there."""
    choices = {}
    for card in {c for r in rows for c in r}:
        me = cards[card]
        if me['language'] == lang: choices[card] = [me]; continue
        there = [c for c in paintings.get(me['painting_id'], []) if c['language'] == lang and c['image_exact']] if me['painting_id'] else []
        if not there: return None
        choices[card] = there
    count = collections.Counter(s for cs in choices.values() for s in {c['set_id'] for c in cs})
    pick = {k: min(cs, key=lambda c: (-count[c['set_id']], c['released_sort'] or '', c['id']))['id'] for k, cs in choices.items()}
    return [[pick[c] for c in r] for r in rows]


def build(catalog):
    db = sqlite3.connect(catalog); db.row_factory = sqlite3.Row
    has = {r['name'] for r in db.execute('PRAGMA table_info(cards)')}
    language = 'c.language' if 'language' in has else 's.language'
    join = '' if 'language' in has else 'JOIN sets s ON s.id=c.set_id'
    cards = {r['id']: dict(r) for r in db.execute(f'SELECT c.id, c.painting_id, {language} language, c.image_exact, c.released_sort, c.set_id FROM cards c {join}')}
    paintings = collections.defaultdict(list)
    for c in cards.values():
        if c['painting_id']: paintings[c['painting_id']].append(c)
    out = []
    for key, d in sorted(decisions().items()):
        if d['kind'] not in SECTIONS: continue
        unknown = [c for r in d['rows'] for c in r if c not in cards]
        if unknown: raise SystemExit(f'{key}: not in the catalog: {unknown}')
        g = dict(id=key, section=d['kind'], title=d['title'], text=d['text'])
        if d['marks']: g['marks'] = d['marks']
        for lang in ('en', 'ja'):
            rows = in_language(d['rows'], lang, cards, paintings)
            if rows: g[lang] = rows
        if 'en' not in g and 'ja' not in g: g['mixed'] = d['rows']
        out.append(g)
    return out


def check(groups):
    """What must hold whatever is decided: every record is accounted for, and nothing unproven is in the app."""
    records, made, errors = intake(), decisions(), []
    if set(records) - set(made): errors.append(f'without a decision: {sorted(set(records) - set(made))}')
    extra = {k for k in made if k not in records and not k.startswith('X')}
    if extra: errors.append(f'decided, but not in the intake: {sorted(extra)}')
    shown = {g['id'] for g in groups}
    if shown != {k for k, d in made.items() if d['kind'] in SECTIONS}: errors.append('the app\'s list and the decisions differ; build it again')
    errors += [f'{k}: no reason given' for k, d in made.items() if not d['text']]
    seen = collections.defaultdict(list)
    for g in groups:
        rows = g.get('en') or g.get('ja') or g['mixed']
        if sum(map(len, rows)) < 2: errors.append(f"{g['id']}: fewer than two cards")
        if 'en' in g and 'ja' in g and [len(r) for r in g['en']] != [len(r) for r in g['ja']]: errors.append(f"{g['id']}: the languages differ in layout")
        seen[g['section'], tuple(sorted(c for r in rows for c in r))].append(g['id'])
    errors += [f'the same cards twice: {ids}' for ids in seen.values() if len(ids) > 1]
    return errors


def report(groups):
    records, made = intake(), decisions()
    count = collections.Counter(d['kind'] for d in made.values())
    ours = sum(k not in records for k in made)
    places = [c for g in groups for r in (g.get('en') or g.get('ja') or g['mixed']) for c in r]
    lines = ['# Connecting cards', '', 'Written by `pipeline/build_connections.py`; change `pipeline/connections/decisions.txt` instead.', '',
             f'The research list has {len(records)} records. {sum(d["kind"] in SECTIONS for k, d in made.items() if k in records)} of them are in the app, and {ours} groups were found '
             'by comparing the edges of neighboring cards by the same artist. Every group was looked at, card by card, before it went in. It is what is known so far, not every connecting card there is.', '',
             '| Section | Groups |', '|---|---|'] + [f'| {t} | {count[s]} |' for s, t in SECTIONS.items()] + [f'| **In the app** | **{len(groups)}** |'] + \
            [f'| {t} | {count[s]} |' for s, t in CLOSED.items()] + ['',
             f'{len(places)} places in groups, {len(set(places))} different cards. {sum("en" in g for g in groups)} groups are complete in English, {sum("ja" in g for g in groups)} in Japanese, '
             f'{sum("mixed" in g for g in groups)} only with cards of both languages together.', '', '## Not in the app', '', '| Record | Cards | Why |', '|---|---|---|']
    for k, d in sorted(made.items()):
        if d['kind'] in CLOSED: lines.append(f"| {k} | {records[k]['Members'].replace(' | ', ', ')} ({records[k]['Release']}) | {CLOSED[d['kind']]}. {d['text']} |")
    return '\n'.join(lines) + '\n'


def written(groups): return '[\n' + ',\n'.join(json.dumps(g, ensure_ascii=False, separators=(',', ':')) for g in groups) + '\n]\n'


if __name__ == '__main__':
    a = argparse.ArgumentParser(description=__doc__); a.add_argument('--catalog'); a = a.parse_args()
    if a.catalog:
        groups = build(a.catalog); OUT.write_text(written(groups)); REPORT.write_text(report(groups))
    else: groups = json.loads(OUT.read_text())
    errors = check(groups)
    print('\n'.join(errors) or f'{len(groups)} groups, {len(intake())} records accounted for')
    sys.exit(bool(errors))
