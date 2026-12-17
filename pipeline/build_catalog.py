#!/usr/bin/env python3
"""Build the read-only Pocket Archive catalog (SQLite) from the pinned CardCorpus snapshot.

Stdlib only. Streams set files one at a time; one transaction.

    # production catalog (stays on your PC; goes into the asset pack)
    python -I pipeline/build_catalog.py --root "C:/.../Pocket Archiveq" --out ../PocketArchiveWork/pack/catalog.sqlite
    # small synthetic-scope fixture for CI (metadata only, no images, flagged fixture=1)
    python -I pipeline/build_catalog.py --root ... --fixture --out PocketArchive/Resources/Fixture/catalog.sqlite

Identity: card id = CardCorpus set id + '/' + card id (e.g. english/base-set/4), which is also the
scanner's `print` format. Never derived from filenames or translated names.
"""
import argparse, csv, datetime, hashlib, json, pathlib, sqlite3, sys

CATALOGS = {'english': 'en', 'japanese': 'ja'}
DIGITAL_SET_TYPES = {'digital', 'pocket', 'tcg_pocket', 'online'}
FIXTURE_SETS = {'english/base-set', 'english/scarlet-violet-151', 'japanese/expansion-pack-base-set',
                'japanese/pokemon-card-151', 'english/legendary-treasures'}

SCHEMA = """
PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE gates(section TEXT PRIMARY KEY, enabled INTEGER NOT NULL DEFAULT 0, reason TEXT NOT NULL, evidence TEXT NOT NULL DEFAULT '');
CREATE TABLE species(dex INTEGER PRIMARY KEY, name_en TEXT NOT NULL, name_ja TEXT NOT NULL, generation INTEGER, category TEXT,
  types TEXT NOT NULL, family_id TEXT, evolves_from INTEGER, height_dm INTEGER, weight_hg INTEGER, artwork TEXT);
CREATE TABLE sets(id TEXT PRIMARY KEY, catalog TEXT NOT NULL, language TEXT NOT NULL, name TEXT NOT NULL, english_name TEXT NOT NULL,
  era_id TEXT, era_name TEXT, type TEXT, printed_total INTEGER, card_count INTEGER, released TEXT, code TEXT, logo TEXT, symbol TEXT, sort INTEGER NOT NULL);
CREATE TABLE cards(id TEXT PRIMARY KEY, set_id TEXT NOT NULL REFERENCES sets(id), local_id TEXT NOT NULL, language TEXT NOT NULL,
  name TEXT NOT NULL, english_name TEXT NOT NULL, number TEXT, number_short TEXT, rarity TEXT, card_type TEXT, credit TEXT,
  painting_id TEXT, default_variant TEXT, released_sort TEXT, image_id TEXT, image_variant TEXT, image_exact INTEGER NOT NULL DEFAULT 0, sort INTEGER NOT NULL);
CREATE TABLE variants(card_id TEXT NOT NULL REFERENCES cards(id), id TEXT NOT NULL, name TEXT NOT NULL, role TEXT, finish TEXT,
  edition TEXT, stamp TEXT, distribution TEXT, tell TEXT, image_id TEXT, image_exact INTEGER NOT NULL DEFAULT 0, sort INTEGER NOT NULL,
  PRIMARY KEY(card_id, id));
CREATE TABLE card_species(card_id TEXT NOT NULL, dex INTEGER NOT NULL, PRIMARY KEY(card_id, dex));
CREATE TABLE artists(id TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE card_artists(card_id TEXT NOT NULL, artist_id TEXT NOT NULL, PRIMARY KEY(card_id, artist_id));
CREATE TABLE pieces(card_id TEXT NOT NULL, format TEXT NOT NULL, position INTEGER NOT NULL, group_key TEXT NOT NULL, PRIMARY KEY(card_id, group_key));
CREATE TABLE images(image_id TEXT PRIMARY KEY, file TEXT NOT NULL, source TEXT NOT NULL, sha256 TEXT NOT NULL, bytes INTEGER NOT NULL);
CREATE VIRTUAL TABLE card_search USING fts5(card_id UNINDEXED, text, tokenize='trigram');
"""
INDEXES = """
CREATE INDEX cards_set ON cards(set_id, sort);
CREATE INDEX cards_painting ON cards(painting_id);
CREATE INDEX cards_number ON cards(number_short);
CREATE INDEX card_species_dex ON card_species(dex);
CREATE INDEX card_artists_artist ON card_artists(artist_id);
CREATE INDEX sets_catalog ON sets(catalog, sort);
CREATE INDEX pieces_group ON pieces(group_key);
"""


def text(x):
    if isinstance(x, dict):
        return str(x.get('text') or x.get('name') or x.get('en') or x.get('id') or '')
    return '' if x is None else str(x)


def load(p):
    return json.loads(p.read_bytes())


def sha256(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--fixture', action='store_true')
    ap.add_argument('--image-hashes', type=pathlib.Path, help='audit image_hashes.csv (skips rehashing 480px files)')
    ap.add_argument('--unavailable', type=pathlib.Path, help='csv of picture ids the source lists but cannot serve (default: single_fetch.csv failures)')
    a = ap.parse_args()
    root = a.root.resolve()
    unavailable = set()
    ucsv = a.unavailable or root / 'pokemon_images_hf960' / 'single_fetch.csv'
    if ucsv.exists():  # evidence: absent from HF copy AND the source image host returned an error
        unavailable = {r['picture_id'] for r in csv.DictReader(ucsv.open(encoding='utf-8')) if r['status'].startswith('failed')}
    cache = root / 'PokemonStrictWork' / 'cache'
    pokeapi = root / 'PocketArchiveWork' / 'pokeapi'
    out = a.out.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_suffix('.building')
    tmp.unlink(missing_ok=True)
    db = sqlite3.connect(tmp)
    db.executescript(SCHEMA)

    index = load(cache / 'index.json')
    snap = hashlib.sha256()
    for p in sorted(cache.rglob('*.json')):
        snap.update(p.relative_to(cache).as_posix().encode() + b'\0' + hashlib.sha256(p.read_bytes()).digest())

    # Local image inventory (production only; the fixture never carries card scans).
    local = {}
    if not a.fixture:
        known = {}
        if a.image_hashes and a.image_hashes.exists():
            known = {r['image_id']: r['sha256'] for r in csv.DictReader(a.image_hashes.open(encoding='utf-8'))}
        for src, folder in (('cardcorpus-img-480', root / 'pokemon_images_480' / 'images'),
                            ('cardcorpus-hf-960', root / 'pokemon_images_hf960' / 'images')):
            if not folder.exists():
                continue
            for p in folder.glob('*.avif'):
                if p.stem in local:
                    continue
                local[p.stem] = (p, src, known.get(p.stem) if src.endswith('480') else None)

    # Species (CardCorpus) + height/weight/evolution (PokeAPI CSV).
    species = load(cache / 'pokemon.json')['species']
    hw, evo = {}, {}
    if (pokeapi / 'pokemon.csv').exists():
        for r in csv.DictReader((pokeapi / 'pokemon.csv').open(encoding='utf-8')):
            if r['is_default'] == '1':
                hw[int(r['species_id'])] = (int(r['height']), int(r['weight']))
        for r in csv.DictReader((pokeapi / 'pokemon_species.csv').open(encoding='utf-8')):
            evo[int(r['id'])] = int(r['evolves_from_species_id']) if r['evolves_from_species_id'] else None
    art_dir = root / 'PokemonAssets' / 'PokemonArtwork' / 'shared'
    for s in species:
        d = int(s['dex'])
        names = s.get('names') or {}
        art = art_dir / f'{d:04d}' / 'official.png'
        db.execute('INSERT INTO species VALUES (?,?,?,?,?,?,?,?,?,?,?)', (
            d, names.get('en') or s['name'], names.get('ja') or '', s.get('generation'), s.get('category'),
            ','.join(s.get('types') or []), (s.get('family') or {}).get('id'), evo.get(d),
            *(hw.get(d) or (None, None)), f'species/{d:04d}.png' if (not a.fixture and art.exists()) else None))

    stats = {'sets': 0, 'cards': 0, 'variants': 0, 'exact_images_expected': set(), 'exact_images_present': set(),
             'variants_no_source_image': 0, 'variants_borrowed': 0, 'variants_source_unavailable': 0, 'digital_sets': []}
    artists = {}
    sort = 0
    for cat, lang in CATALOGS.items():
        for s in load(cache / 'sets' / f'{cat}.json')['sets']:
            if a.fixture and s['id'] not in FIXTURE_SETS:
                continue
            if str(s.get('type', '')).lower() in DIGITAL_SET_TYPES:
                stats['digital_sets'].append(s['id']); continue  # physical cards only, excluded by metadata
            sort += 1
            era = s.get('era') or {}
            db.execute('INSERT INTO sets VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (
                s['id'], cat, lang, text(s.get('name')), text(s.get('englishName') or s.get('name')), era.get('id'), era.get('name'),
                s.get('type'), s.get('printedTotal'), s.get('cardCount'), text(s.get('released')), s.get('code'),
                s.get('logo'), s.get('symbol'), sort))
            stats['sets'] += 1
            for ci, c in enumerate(load(cache / 'sets' / f"{s['id']}.json")['cards']):
                cid = f"{c['set']}/{c['id']}"
                num = c.get('number') or {}
                pic = (c.get('picture') or {}).get('front') or {}
                of = pic.get('of') or {}
                own = not of or (of.get('set') == c['set'] and of.get('card') == c['id'])
                iid = pic.get('image') if own else None
                db.execute('INSERT INTO cards VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (
                    cid, c['set'], c['id'], c.get('language') or lang, text(c.get('name')), text(c.get('englishName') or c.get('name')),
                    num.get('printed'), num.get('short'), c.get('rarity'), c.get('cardType'), c.get('credit'),
                    (c.get('painting') or {}).get('id'), c.get('defaultVariant'), (c.get('released') or {}).get('sort'),
                    iid, of.get('id') if own else None, 1 if (iid and iid in local) else 0, ci))
                stats['cards'] += 1
                for sp in c.get('species') or []:
                    db.execute('INSERT OR IGNORE INTO card_species VALUES (?,?)', (cid, int(sp['id'])))
                for ar in c.get('artists') or []:
                    artists.setdefault(ar['id'], ar.get('name') or ar['id'])
                    db.execute('INSERT OR IGNORE INTO card_artists VALUES (?,?)', (cid, ar['id']))
                pcs = c.get('pieces') or []
                for pc in ([pcs] if isinstance(pcs, dict) else pcs):  # source stores one object per card
                    key = pc['format'] + ':' + ','.join(sorted(f"{x['set']}/{x['id']}" for x in pc.get('cards') or []))
                    db.execute('INSERT OR IGNORE INTO pieces VALUES (?,?,?,?)', (cid, pc['format'], pc.get('position') or 0, key))
                for vi, v in enumerate(c.get('variants') or []):
                    vp = (v.get('picture') or {}).get('front') or {}
                    vof = vp.get('of') or {}
                    vown = not vof or (vof.get('set') == c['set'] and vof.get('card') == c['id'] and vof.get('id') in (None, v['id']))
                    viid = vp.get('image') if vown else None
                    if viid in unavailable:
                        stats['variants_source_unavailable'] += 1; viid = None
                    if not vp.get('image'):
                        stats['variants_no_source_image'] += 1
                    elif not vown:
                        stats['variants_borrowed'] += 1
                    if viid:
                        stats['exact_images_expected'].add(viid)
                        if viid in local:
                            stats['exact_images_present'].add(viid)
                    dist = ', '.join(text(d) for d in v.get('distributions') or [])
                    db.execute('INSERT INTO variants VALUES (?,?,?,?,?,?,?,?,?,?,?,?)', (
                        cid, v['id'], text(v.get('name')), v.get('role'), v.get('finish'), v.get('edition'), text(v.get('stamp')),
                        dist or None, text(v.get('tell')) or None, viid, 1 if (viid and viid in local) else 0, vi))
                    stats['variants'] += 1
                sp_names = ' '.join(text(x.get('name')) for x in c.get('species') or [])
                db.execute('INSERT INTO card_search VALUES (?,?)', (cid, ' '.join(filter(None, [
                    text(c.get('name')), text(c.get('englishName')), num.get('printed'), num.get('short'),
                    text(s.get('englishName')), text(s.get('name')), sp_names]))))
    db.executemany('INSERT INTO artists VALUES (?,?)', sorted(artists.items()))

    # Copy-plan for images actually referenced (exact only) + species art.
    used = stats['exact_images_present'] | {r[0] for r in db.execute('SELECT image_id FROM cards WHERE image_exact=1')}
    for iid in sorted(used):
        p, src, h = local[iid]
        db.execute('INSERT INTO images VALUES (?,?,?,?,?)', (iid, f'images/{iid[:2]}/{iid}.avif', src, h or sha256(p), p.stat().st_size))

    # Release gates: default closed; open only on evidence. Fixture gates are always closed for release.
    decl = {c['id']: c for c in index['catalogs']}
    counts_ok = all(db.execute('SELECT COUNT(*) FROM cards c JOIN sets s ON s.id=c.set_id WHERE s.catalog=?', (k,)).fetchone()[0]
                    == decl[k]['cardCount'] for k in CATALOGS) and not a.fixture
    missing = len(stats['exact_images_expected'] - stats['exact_images_present'])
    species_ok = len(species) == 1025 and sorted(int(s['dex']) for s in species) == list(range(1, 1026))
    art_ok = species_ok and all((art_dir / f'{d:04d}' / 'official.png').exists() for d in range(1, 1026))
    hw_ok = len(hw) >= 1025 and all(d in hw for d in range(1, 1026))
    catalog_ok = counts_ok and missing == 0
    gates = [
        ('catalog', catalog_ok, 'Every card record of the pinned EN+JA snapshot present, and every exact picture the source publishes is present locally.'
         if catalog_ok else f'{missing} exact source pictures missing locally' if not a.fixture else 'Fixture data: never a release catalog',
         json.dumps({'missing_exact_images': missing, 'variants_no_source_image': stats['variants_no_source_image'],
                     'variants_borrowed_picture': stats['variants_borrowed']})),
        ('pokedex', catalog_ok and species_ok and art_ok and hw_ok, 'Requires catalog gate, 1025 species, 1025 official artworks, height/weight for all.', ''),
        ('set_logos', False, 'Source lacks logos for 296 EN/JA sets; textual headings are used instead.', ''),
        ('era_logos', False, 'No verified complete official era branding.', ''),
        ('artists', False, 'Artist thumbnails (fixed crops) not yet produced and verified for the full directory.', ''),
        ('cameos', False, 'No independently verified complete cameo inventory.', ''),
        ('connecting_art', False, 'Source pieces data not independently verified for geometry and completeness.', ''),
        ('scanner', False, 'CardCorpus model integration not validated on iOS.', ''),
        ('prices', False, 'No price source connected in this build; prices are never fabricated.', ''),
        ('artwork_explorer', False, 'Research only.', ''), ('palette_search', False, 'Research only.', ''),
        ('visual_similarity', False, 'Research only.', ''), ('family_tree', False, 'Relationship audit not complete.', ''),
        ('history_museum', False, 'Research only.', ''),
    ]
    db.executemany('INSERT INTO gates VALUES (?,?,?,?)', [(g, 1 if (ok and not a.fixture) else 0, r, e) for g, ok, r, e in gates])
    db.executemany('INSERT INTO meta VALUES (?,?)', [
        ('schema_version', '1'), ('fixture', '1' if a.fixture else '0'),
        ('source', 'CardCorpus'), ('source_version', index.get('version', '')), ('source_snapshot_sha256', snap.hexdigest()),
        ('built_at', datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')),
        ('image_sources', 'img.cardcorpus.com s1/480 (pre-existing local download); HF cardcorpus/pokemon-card-pictures@c07ff03'),
        ('counts', json.dumps({k: v if isinstance(v, int) else len(v) for k, v in stats.items() if k != 'digital_sets'})),
    ])
    db.executescript(INDEXES)
    db.commit()
    assert db.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'
    db.execute('PRAGMA journal_mode=DELETE')
    db.close()
    tmp.replace(out)
    print(json.dumps({k: v if isinstance(v, (int, list)) else len(v) for k, v in stats.items()}, indent=1))
    print('gates:', {g: ok and not a.fixture for g, ok, _, _ in gates})


if __name__ == '__main__':
    sys.exit(main())
