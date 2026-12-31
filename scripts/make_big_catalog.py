#!/usr/bin/env python3
"""A stand-in catalog as large as the real one, to see whether the app stays quick with it (scripts/speed_tour.sh).

Which cards there are, and the colors, scenes and crops of their artwork, comes from the app's own Resources/artwork.sqlite: numbers and
ids only. Names, versions, releases and illustrators are borrowed from the demo catalog or made up, and so are the pictures.
CI only: never committed, published or installed on a phone.

    python3 scripts/make_big_catalog.py --demo /tmp/demo --out /tmp/big      (--demo: made by make_demo_pack.py --sets)
"""
import argparse, pathlib, random, shutil, sqlite3, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'pipeline'))
import artwork_tables  # noqa: E402
ILLUSTRATORS, RELEASES = 493, 2297     # as many as the catalog of December 2026 has
ENDINGS = ['', '', '', '', '', ' ex', ' V', ' VMAX', '-GX', ' BREAK']


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--demo', required=True, type=pathlib.Path); ap.add_argument('--out', required=True, type=pathlib.Path)
    a = ap.parse_args(); a.out.mkdir(parents=True, exist_ok=True)
    shutil.copy(a.demo / 'catalog.sqlite', a.out / 'catalog.sqlite')
    pictures = a.out / 'images'
    if not pictures.exists(): pictures.symlink_to(a.demo.resolve() / 'images')
    db = sqlite3.connect(a.out / 'catalog.sqlite'); r = random.Random(7)
    db.execute('ATTACH ? AS art', (str(ROOT / 'PocketArchive/Resources/artwork.sqlite'),))

    sets = {i: (lang, day or '1999-01-01', n, ja, en, count or 0) for i, lang, day, n, ja, en, count in
            db.execute('SELECT id, language, released, sort, name, english_name, card_count FROM sets')}
    have = {i for i, in db.execute('SELECT id FROM main.cards')}
    species = {d: (en, ja) for d, en, ja in db.execute('SELECT dex, name_en, name_ja FROM species')}
    drawn = {k: [i for i, in db.execute('SELECT DISTINCT image_id FROM main.cards WHERE card_type=? AND image_exact=1 ORDER BY 1', (k,))] for k in ('pokemon', 'trainer', 'energy')}
    helpers = [n for n in db.execute("SELECT DISTINCT english_name, name FROM main.cards WHERE card_type='trainer' ORDER BY 1")]
    basics = [n for n in db.execute("SELECT DISTINCT english_name, name FROM main.cards WHERE card_type='energy' ORDER BY 1")]
    rarities = [n for n, in db.execute('SELECT DISTINCT rarity FROM main.cards WHERE rarity IS NOT NULL ORDER BY 1')]

    # Each artwork's first English and first Japanese card are known. The other printings go to the artworks that have some left.
    arts, of, left = {}, {}, {'en': [], 'ja': []}
    for n, key, dex, printings, kind, en, ja in db.execute('SELECT id, key, dex, printings, kind, en, ja FROM art.arts ORDER BY id'):
        arts[n] = (key, dex, kind); mine = [c for c in (en, ja) if c]
        for c in mine: of[c] = n
        for k in range(printings - len(mine)): left['ja' if en is None or (ja and k % 2) else 'en'].append(n)
    for l in left.values(): r.shuffle(l)
    every = sorted(arts)
    ids = sorted(({c for c, in db.execute('SELECT card FROM art.art_crops')} | set(of)) - have)
    ids = [c for c in ids if c.rsplit('/', 1)[0] in sets]

    people = [(f'illustrator-{n}', f'Sample Illustrator {n}') for n in range(ILLUSTRATORS - db.execute('SELECT COUNT(*) FROM artists').fetchone()[0])]
    db.executemany('INSERT INTO artists VALUES (?,?)', people); people = db.execute('SELECT id, name FROM artists ORDER BY id').fetchall()
    weights = [1 / (n + 2) for n in range(len(people))]; r.shuffle(weights)     # a few drew a great deal
    cards, versions, found, kinds, drew = [], [], [], [], []
    for k, cid in enumerate(ids):
        sid, local = cid.rsplit('/', 1); lang, day, place, ja, en, count = sets[sid]
        art = of.get(cid) or (left[lang].pop() if left[lang] else r.choice(every))
        key, dex, kind = arts[art]; what = kind if kind in ('pokemon', 'energy') else 'trainer'
        if what == 'pokemon':
            name = species.get(dex, ('Sample Pokémon', 'みほん')); end = ENDINGS[(art * 7 + len(cid)) % len(ENDINGS)]
            name = (name[0] + end, name[1] + end)
        else: name = (basics if what == 'energy' else helpers)[art % len(basics if what == 'energy' else helpers)]
        short = local.lstrip('0') or local; number = f'{short}/{count}' if short.isdigit() and count else local.upper()
        who = r.choices(people, weights)[0]; picture = drawn[what][(art * 31) % len(drawn[what])]
        finishes = [r.choices(['non_holo', 'holo', 'cosmos_holo'], [61, 30, 1])[0]] + ['reverse_holo'] * (r.random() < .27) + ['non_holo'] * (r.random() < .27)
        first = finishes[0].replace('_', '-')
        cards.append((cid, sid, local, lang, name[1] if lang == 'ja' else name[0], name[0], number, short, r.choice(rarities), what, who[1],
                      None if key.startswith('c:') else key, first, f'{day}.00 {sid} {k:05d}', picture, first, 1, 1_000_000 + place * 1000 + k % 1000))
        for n, f in enumerate(finishes):
            vid = first if n == 0 else 'reverse' if f == 'reverse_holo' else 'stamped'
            versions.append((cid, vid, {'non_holo': 'Regular', 'reverse_holo': 'Reverse holo'}.get(f, 'Holo') if vid != 'stamped' else 'Stamped', 'standard' if n == 0 else 'parallel', f, None,
                             'Sample stamp' if vid == 'stamped' else '', None, None, picture, 1, n))
        if what == 'pokemon' and dex in species: kinds.append((cid, dex))
        drew.append((cid, who[0]))
        found.append((cid, f'{name[1] if lang == "ja" else name[0]} {name[0]} {number} {short} {en} {ja} {species[dex][0] if what == "pokemon" and dex in species else ""}'))
    for table, rows, n in (('cards', cards, 18), ('variants', versions, 12), ('card_search', found, 2), ('card_species', kinds, 2), ('card_artists', drew, 2)):
        db.executemany(f'INSERT INTO main.{table} VALUES ({",".join("?" * n)})', rows)
    db.execute('DELETE FROM artist_info')
    db.execute("""INSERT INTO artist_info SELECT a.artist_id, COUNT(*), MIN(c.released_sort), MAX(c.released_sort), MIN(c.id)
                  FROM card_artists a JOIN main.cards c ON c.id=a.card_id GROUP BY 1""")

    sorts = [c for c, in db.execute('SELECT DISTINCT category FROM distributions ORDER BY 1')]; first = db.execute('SELECT COUNT(*) FROM distributions').fetchone()[0]
    db.executemany('INSERT INTO distributions VALUES (?,?,?,NULL,?,NULL)', [(f'sample-{n}', f'Sample release {n}', sorts[n % len(sorts)], 'A made-up release.') for n in range(first, RELEASES)])
    db.executemany('INSERT INTO variant_distributions VALUES (?,?,?)', {(v[0], v[1], f'sample-{r.randrange(first, RELEASES)}') for v in r.sample(versions, 8400)})
    for t in artwork_tables.TABLES: db.execute(f'DROP TABLE IF EXISTS main.{t}')      # so that the app reads its own
    db.execute("UPDATE meta SET value='Stand-in of full size' WHERE key='source'")
    db.commit(); db.execute('DETACH art'); db.execute('ANALYZE'); db.commit()
    count = lambda t: db.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0]  # noqa: E731
    print(', '.join(f'{count(t):,} {t}' for t in ('cards', 'variants', 'sets', 'artists', 'distributions')), f'in {a.out}'); db.close()


if __name__ == '__main__':
    main()
