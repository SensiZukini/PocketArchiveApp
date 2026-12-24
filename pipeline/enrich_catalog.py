#!/usr/bin/env python3
"""Add the discovery features to a catalog built by build_catalog.py. Every row cites its source.

Sources (all pinned, nothing fabricated):
  --cardcorpus   CardCorpus dataset checkout at the catalog's own release: artists, paintings
                 (reprints / counterparts / parallels), distributions + series, collections, eras, vocabulary,
                 marketplace product ids, ids/tcgdex.json, and text/ (what each card prints)
  --tcgdex       TCGdex cards-database checkout (MIT): community-documented `cameoDexIds`
  --marks        pokemon_set_marks/ from fetch_set_marks.py: set logos and symbols
  --scanner      the folder build_scanner.py wrote; the same one build_pack.py packs
  --artwork      compute_artwork.py's output: pal-*.npz (palettes) and emb-*.npz (SigLIP 2 embeddings, one per painting)
  --text-model   the same model's text half (onnx/text_model.onnx) with --tokenizer (tokenizer.json), for the tags
  --tag-review   JSON of hand-checked tag precision; only tags that passed review are published

    python -I pipeline/enrich_catalog.py --catalog X.sqlite --cardcorpus ... --tcgdex ... [--fixture]
"""
import argparse, colorsys, json, pathlib, re, sqlite3, sys
from collections import defaultdict

# WITHOUT ROWID on the long tables: their keys would otherwise be stored twice, 60 MB in all.
SCHEMA = """
CREATE TABLE IF NOT EXISTS artist_info(id TEXT PRIMARY KEY, card_count INTEGER NOT NULL, first_sort TEXT, last_sort TEXT, cover_card TEXT);
CREATE TABLE IF NOT EXISTS cameos(card_id TEXT NOT NULL, dex INTEGER NOT NULL, via TEXT NOT NULL, PRIMARY KEY(card_id, dex));
CREATE TABLE IF NOT EXISTS card_links(card_id TEXT NOT NULL, kind TEXT NOT NULL, other_id TEXT NOT NULL, differs TEXT, PRIMARY KEY(card_id, kind, other_id)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS distributions(id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL, series_id TEXT, description TEXT, first_sort TEXT);
CREATE TABLE IF NOT EXISTS distribution_series(id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT, description TEXT);
CREATE TABLE IF NOT EXISTS variant_distributions(card_id TEXT NOT NULL, variant_id TEXT NOT NULL, distribution_id TEXT NOT NULL, PRIMARY KEY(card_id, variant_id, distribution_id));
CREATE TABLE IF NOT EXISTS collections(id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT, coverage TEXT, sort INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS collection_items(collection_id TEXT NOT NULL, section TEXT NOT NULL, card_id TEXT NOT NULL, variant_id TEXT, note TEXT, sort INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS vocab(kind TEXT NOT NULL, id TEXT NOT NULL, label TEXT NOT NULL, tell TEXT, PRIMARY KEY(kind, id));
CREATE TABLE IF NOT EXISTS market_ids(card_id TEXT NOT NULL, variant_id TEXT NOT NULL, tcgplayer INTEGER, cardmarket INTEGER, PRIMARY KEY(card_id, variant_id)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS card_info(card_id TEXT PRIMARY KEY, description TEXT, error_states TEXT);
CREATE TABLE IF NOT EXISTS set_info(set_id TEXT PRIMARY KEY, description TEXT, era_position INTEGER, logo_file TEXT, symbol_file TEXT);
CREATE TABLE IF NOT EXISTS similar(card_id TEXT NOT NULL, other_id TEXT NOT NULL, rank INTEGER NOT NULL, score REAL NOT NULL, PRIMARY KEY(card_id, rank)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS palettes(card_id TEXT NOT NULL, rank INTEGER NOT NULL, rgb TEXT NOT NULL, weight REAL NOT NULL, PRIMARY KEY(card_id, rank)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS card_colors(card_id TEXT NOT NULL, color TEXT NOT NULL, weight REAL NOT NULL, PRIMARY KEY(card_id, color)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS card_tags(card_id TEXT NOT NULL, tag TEXT NOT NULL, score REAL NOT NULL, PRIMARY KEY(card_id, tag)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS card_text(card_id TEXT PRIMARY KEY, hp INTEGER, checked TEXT NOT NULL, body TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS tag_info(tag TEXT PRIMARY KEY, grp TEXT NOT NULL, label TEXT NOT NULL, precision REAL, reviewed INTEGER NOT NULL);
"""
INDEXES = """
CREATE INDEX IF NOT EXISTS cameos_dex ON cameos(dex);
CREATE INDEX IF NOT EXISTS links_other ON card_links(other_id);
CREATE INDEX IF NOT EXISTS vd_dist ON variant_distributions(distribution_id);
CREATE INDEX IF NOT EXISTS ci_coll ON collection_items(collection_id, sort);
CREATE INDEX IF NOT EXISTS colors_color ON card_colors(color, weight);
CREATE INDEX IF NOT EXISTS tags_tag ON card_tags(tag, score);
"""
# Named colours for palette search (HSV rules on the palette's colours).
COLORS = ['red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'pink', 'brown', 'black', 'gray', 'white']

# Artwork explorer vocabulary: (tag, group, label, prompt). Published only if --tag-review passed it.
TAGS = [
    ('forest', 'scenery', 'Forest', 'an illustration of a forest with trees'),
    ('ocean', 'scenery', 'Sea & water', 'an illustration of the sea or a lake with water'),
    ('underwater', 'scenery', 'Underwater', 'an underwater illustration below the surface of the sea'),
    ('beach', 'scenery', 'Beach', 'an illustration of a sandy beach by the sea'),
    ('mountains', 'scenery', 'Mountains', 'an illustration of mountains and rocky peaks'),
    ('cave', 'scenery', 'Cave', 'an illustration inside a dark rocky cave'),
    ('city', 'scenery', 'City & buildings', 'an illustration of a city street with buildings'),
    ('indoors', 'scenery', 'Indoors', 'an illustration of an indoor room with furniture'),
    ('field', 'scenery', 'Meadow & field', 'an illustration of a grassy meadow with flowers'),
    ('desert', 'scenery', 'Desert', 'an illustration of a sandy desert'),
    ('snow', 'scenery', 'Snow & ice', 'an illustration of a snowy icy landscape'),
    ('volcano', 'scenery', 'Volcano & lava', 'an illustration of a volcano with lava and fire'),
    ('sky', 'scenery', 'Sky', 'an illustration of a creature flying high in the open sky among clouds'),
    ('space', 'scenery', 'Space & stars', 'an illustration of outer space with stars and planets'),
    ('sunny', 'weather', 'Sunny', 'a bright sunny day with clear blue sky'),
    ('rain', 'weather', 'Rain', 'a rainy scene with falling rain drops'),
    ('snowfall', 'weather', 'Snowfall', 'a scene with snowflakes falling'),
    ('storm', 'weather', 'Storm & lightning', 'a stormy scene with dark clouds and lightning'),
    ('sunset', 'time', 'Sunset', 'a scene at sunset with an orange sky'),
    ('night', 'time', 'Night', 'a scene at night with a dark sky and the moon'),
    ('cozy', 'mood', 'Cozy & calm', 'a cozy calm peaceful cute scene'),
    ('action', 'mood', 'Action', 'a dynamic action scene with an attack and energy blast'),
    ('spooky', 'mood', 'Spooky', 'a dark spooky eerie scene'),
    ('cg', 'style', '3D & clay models', 'a 3D computer generated render'),
    ('watercolor', 'style', 'Watercolor', 'a soft watercolor painting'),
    ('painterly', 'style', 'Painterly', 'a detailed oil painting with visible brush strokes'),
    ('lineart', 'style', 'Flat & line art', 'a flat cartoon illustration with bold outlines'),
]


def load(p):
    return json.loads(pathlib.Path(p).read_bytes())


def text(x):
    return (x or {}).get('text') if isinstance(x, dict) else x


def chunks(folder, what):
    """compute_artwork.py's output put back together: picture ids and one row each."""
    import numpy as np
    z = [np.load(f) for f in sorted(folder.glob(f'{what}-[0-9]*.npz'))]
    return [str(i) for c in z for i in c['ids']], np.concatenate([c[what] for c in z]).astype(np.float32)


def tag_scores(E, text_model, tokenizer):
    """How much better each embedding fits a tag's prompt than it fits the prompts on average, by cosine. Without the average,
    pictures that resemble any description at all would crowd the top of every tag."""
    import numpy as np, onnxruntime as ort
    from tokenizers import Tokenizer
    tok = Tokenizer.from_file(str(tokenizer)).compile()   # tokenizers 1.0 or later; the file itself pads to the model's 64 tokens
    ids = np.array([tok.encode(t[3].lower()).ids for t in TAGS], np.int64)
    assert ids.shape == (len(TAGS), 64), ids.shape
    m = ort.InferenceSession(str(text_model), providers=['CPUExecutionProvider'])
    T = m.run(['pooler_output'], {'input_ids': ids})[0]
    S = E @ (T / np.linalg.norm(T, axis=1, keepdims=True)).T
    return S - S.mean(1, keepdims=True)


# Pictures of Energy cards, Items and Tools show an object, not a scene, so they get no tags. Old trainers and many
# Japanese ones don't say what kind they are: those count as an Item when a card of that name or painting does.
NO_SCENE = """WITH k AS (SELECT c.image_id, c.painting_id, c.name, c.english_name, c.card_type, json_extract(t.body, '$.subtype') AS kind
                         FROM cards c LEFT JOIN card_text t ON t.card_id=c.id WHERE c.card_type IN ('energy', 'trainer')),
              item AS (SELECT * FROM k WHERE card_type='trainer' AND kind IN ('Item', 'Pokémon Tool', 'Pokémon Tool F', 'Technical Machine', 'Rocket''s Secret Machine'))
              SELECT image_id FROM k WHERE image_id IS NOT NULL AND (card_type='energy' OR kind IN (SELECT kind FROM item)
              OR ((kind IS NULL OR kind='Trainer') AND (painting_id IN (SELECT painting_id FROM item) OR name IN (SELECT name FROM item)
                  OR english_name IN (SELECT name FROM item) OR english_name IN (SELECT english_name FROM item)
                  OR english_name LIKE '%Technical Machine%')))"""


def color_name(r, g, b):
    h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    if v < 0.18: return 'black'
    if s < 0.15: return 'white' if v > 0.85 else 'gray'
    h *= 360
    if (h < 40 and v < 0.55 and s > 0.2) or (20 <= h < 45 and s < 0.5 and v < 0.7): return 'brown'
    if h < 15 or h >= 345: return 'pink' if (s < 0.5 and v > 0.7) else 'red'
    if h < 40: return 'orange'
    if h < 68: return 'yellow'
    if h < 160: return 'green'
    if h < 195: return 'teal'
    if h < 255: return 'blue'
    if h < 290: return 'purple'
    return 'pink'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--cardcorpus', required=True, type=pathlib.Path, help='checkout root (contains v1/)')
    ap.add_argument('--sets-cache', required=True, type=pathlib.Path, help='PokemonStrictWork/cache (same snapshot; holds sets/)')
    ap.add_argument('--tcgdex', type=pathlib.Path)
    ap.add_argument('--marks', type=pathlib.Path)
    ap.add_argument('--scanner', type=pathlib.Path, help='build_scanner.py output; the scanner stays closed without it')
    ap.add_argument('--artwork', type=pathlib.Path)
    ap.add_argument('--tag-review', type=pathlib.Path)
    ap.add_argument('--text-model', type=pathlib.Path)
    ap.add_argument('--tokenizer', type=pathlib.Path)
    ap.add_argument('--release', required=True, help='CardCorpus dataset tag of the checkout, e.g. 2026-12-22.2')
    a = ap.parse_args()
    v1 = a.cardcorpus / 'v1'
    db = sqlite3.connect(a.catalog)
    db.executescript(SCHEMA)
    fixture = db.execute("SELECT value FROM meta WHERE key='fixture'").fetchone()[0] == '1'
    snapshot_ok = load(v1 / 'index.json').get('version') == db.execute("SELECT value FROM meta WHERE key='source_version'").fetchone()[0]
    cards = {r[0]: r for r in db.execute('SELECT id, painting_id, image_id, image_exact, card_type, released_sort FROM cards')}
    sets = {r[0] for r in db.execute('SELECT id FROM sets')}
    by_painting = defaultdict(list)
    for cid, pid, *_ in cards.values():
        if pid: by_painting[pid].append(cid)
    ev = {}

    # Vocabulary labels (finish, edition, stamp, errorState, distribution, rarity, setType, material, piece).
    voc = load(v1 / 'vocabulary.json')
    for kind in ('finish', 'edition', 'stamp', 'errorState', 'distribution', 'rarity', 'setType', 'material', 'piece', 'differs', 'role'):
        for k, x in voc.get(kind, {}).items():
            db.execute('INSERT OR REPLACE INTO vocab VALUES (?,?,?,?)', (kind, k, x['label'], x.get('tell')))

    # Eras order and set descriptions/marks.
    era_pos = {e['id']: e['position'] for e in load(v1 / 'eras.json')['eras']}
    marks_missing = 0
    for sid, era_id, logo, symbol in db.execute('SELECT id, era_id, logo, symbol FROM sets').fetchall():
        lf = sf = None
        for kind, pid in (('logo', logo), ('symbol', symbol)):
            if not pid or not a.marks: continue
            p = a.marks / kind / f'{pid}.avif'
            if p.exists():
                rel = f'marks/{kind}/{pid}.avif'
                if kind == 'logo': lf = rel
                else: sf = rel   # build_pack.py packs set_info files from <root>/pokemon_set_marks
            else:
                marks_missing += 1
        db.execute('INSERT OR REPLACE INTO set_info VALUES (?,?,?,?,?)', (sid, None, era_pos.get(era_id), None if fixture else lf, None if fixture else sf))
    ev['set_marks_missing'] = marks_missing

    # Per-card extras from the set files the catalog was built from (descriptions, error states, distributions).
    for sid in sorted(sets):
        f = a.sets_cache / 'sets' / f'{sid}.json'
        if not f.exists(): continue
        s = load(f)
        db.execute('UPDATE set_info SET description=? WHERE set_id=?', (text(s.get('description')), sid))
        for c in s['cards']:
            cid = f"{c['set']}/{c['id']}"
            errs = sorted({v['errorState'] for v in c.get('variants') or [] if v.get('errorState')})
            if c.get('description') or errs:
                db.execute('INSERT OR REPLACE INTO card_info VALUES (?,?,?)', (cid, text(c.get('description')), ','.join(errs) or None))
            for v in c.get('variants') or []:
                for d in v.get('distributions') or []:
                    db.execute('INSERT OR IGNORE INTO variant_distributions VALUES (?,?,?)', (cid, v['id'], d['id']))

    # Artists: directory stats + cover card (earliest card with an exact picture).
    db.execute('DELETE FROM artist_info')
    db.execute("""INSERT INTO artist_info SELECT ca.artist_id, COUNT(*), MIN(c.released_sort), MAX(c.released_sort),
                  (SELECT c2.id FROM card_artists ca2 JOIN cards c2 ON c2.id=ca2.card_id WHERE ca2.artist_id=ca.artist_id
                   ORDER BY c2.image_exact DESC, c2.released_sort DESC LIMIT 1)
                  FROM card_artists ca JOIN cards c ON c.id=ca.card_id GROUP BY ca.artist_id""")
    ev['artists'] = db.execute('SELECT COUNT(*) FROM artist_info').fetchone()[0]

    # Family trees: counterparts / reprints / parallels from every painting file, kept where both ends are in the catalog.
    n_links = 0
    for pid in sorted(by_painting):
        f = v1 / 'paintings' / f'{pid}.json'
        if not f.exists(): continue
        p = load(f)
        for set_id, prints in p.get('prints', {}).items():
            for local, pr in prints.items():
                cid = f'{set_id}/{local}'
                if cid not in cards: continue
                L = pr.get('links') or {}
                rows = [('counterpart', f"{x['set']}/{x['id']}", None) for x in (L.get('counterparts') or {}).values()]
                if L.get('reprintOf'):
                    x = L['reprintOf']; rows.append(('reprint_of', f"{x.get('set', set_id)}/{x['id']}", ','.join(x.get('differs') or [])))
                rows += [('reprint', f"{x.get('set', set_id)}/{x['id']}", ','.join(x.get('differs') or [])) for x in L.get('reprints') or []]
                rows += [('parallel', f"{x.get('set', set_id)}/{x['id']}", None) for x in L.get('parallels') or []]
                for kind, other, differs in rows:
                    if other in cards and other != cid:
                        db.execute('INSERT OR IGNORE INTO card_links VALUES (?,?,?,?)', (cid, kind, other, differs)); n_links += 1
    ev['card_links'] = n_links

    # Distributions, series, collections (EN/JA rows only).
    series_of = {}
    for f in sorted((v1 / 'distribution-series').glob('*.json')):
        s = load(f)
        db.execute('INSERT OR REPLACE INTO distribution_series VALUES (?,?,?,?)', (s['id'], s['name'], s.get('category'), text(s.get('description'))))
        for d in s.get('distributions') or []:
            series_of[d['id']] = s['id']
    used = {r[0] for r in db.execute('SELECT DISTINCT distribution_id FROM variant_distributions')}
    for d in load(v1 / 'distributions.json')['distributions']:
        if d['id'] not in used: continue
        full = load(v1 / 'distributions' / f"{d['id']}.json")
        first = db.execute('SELECT MIN(c.released_sort) FROM variant_distributions vd JOIN cards c ON c.id=vd.card_id WHERE vd.distribution_id=?', (d['id'],)).fetchone()[0]
        db.execute('INSERT OR REPLACE INTO distributions VALUES (?,?,?,?,?,?)', (d['id'], d['name'], d['category'], series_of.get(d['id']), text(full.get('description')), first))
    ev['distributions'] = db.execute('SELECT COUNT(*) FROM distributions').fetchone()[0]
    db.execute('DELETE FROM collections'); db.execute('DELETE FROM collection_items')
    for ci, col in enumerate(load(v1 / 'collections.json')['collections']):
        k = 0
        for sec in col['sections']:
            for v in sec['variants']:
                cid = f"{v['set']}/{v.get('card') or v['id']}"
                if cid not in cards: continue
                db.execute('INSERT INTO collection_items VALUES (?,?,?,?,?,?)', (col['id'], sec['title'], cid, v['id'] if v.get('card') else None, v.get('note'), k)); k += 1
        if k:
            db.execute('INSERT INTO collections VALUES (?,?,?,?,?)', (col['id'], col['title'], col['description'], col['coverage'], ci))

    # Marketplace product ids (exact TCGplayer / Cardmarket product pages).
    for sid in sorted(sets):
        f = v1 / 'marketplaces' / f'{sid}.json'
        if not f.exists(): continue
        for local, c in load(f).get('cards', {}).items():
            cid = f'{sid}/{local}'
            if cid not in cards: continue
            for vid, m in (c.get('variants') or {}).items():
                db.execute('INSERT OR REPLACE INTO market_ids VALUES (?,?,?,?)', (cid, vid, (m.get('tcgplayer') or {}).get('product'), (m.get('cardmarket') or {}).get('product')))

    # Cameos: TCGdex community data, joined by CardCorpus's own tcgdex id table, then carried to every print of the same painting.
    n_cameo_src = 0
    if a.tcgdex:
        ids = load(v1 / 'ids' / 'tcgdex.json')['cards']
        db.execute('DELETE FROM cameos')
        for f in list(a.tcgdex.glob('data/**/*.ts')) + list(a.tcgdex.glob('data-asia/**/*.ts')):
            t = f.read_text(encoding='utf-8')
            m = re.search(r'cameoDexIds:\s*\[([^\]]*)\]', t)
            if not m: continue
            sm = re.search(r"\bid:\s*['\"]([^'\"]+)['\"]", f.parent.with_suffix('.ts').read_text(encoding='utf-8')) if f.parent.with_suffix('.ts').exists() else None
            if not sm: continue
            lang = 'ja' if 'data-asia' in f.as_posix() else 'en'
            p = ids.get(lang, {}).get(f'{sm.group(1)}-{f.stem}')
            if not p: continue
            cid = f"{p['set']}/{p['id']}"
            if cid not in cards and not fixture: continue
            n_cameo_src += 1
            targets = by_painting.get(cards[cid][1], [cid]) if cid in cards and cards[cid][1] else [cid]
            for dex in (int(x) for x in re.findall(r'\d+', m.group(1))):
                for t_id in targets:
                    if t_id in cards:
                        db.execute('INSERT OR IGNORE INTO cameos VALUES (?,?,?)', (t_id, dex, 'tcgdex' if t_id == cid else 'same-painting'))
    ev['cameo_source_cards'] = n_cameo_src
    ev['cameo_cards'] = db.execute('SELECT COUNT(DISTINCT card_id) FROM cameos').fetchone()[0]

    sim_ok = False

    # What each card prints: HP, abilities, attacks, rules, weakness, flavour text. Empty parts are left out.
    db.execute('DELETE FROM card_text')
    for sid in sorted(sets):
        f = v1 / 'text' / f'{sid}.json'
        if not f.exists(): continue
        for c in load(f)['cards']:
            cid = f"{c['set']}/{c['id']}"
            body = {k: v for k, v in (c.get('text') or {}).items() if v not in (None, '', [], {})}
            if cid not in cards or fixture or not body: continue   # the public fixture never carries printed card text
            db.execute('INSERT INTO card_text VALUES (?,?,?,?)', (cid, body.pop('hp', None), c['checked'], json.dumps(body, ensure_ascii=False, separators=(',', ':'))))
    ev['cards_with_text'] = db.execute('SELECT COUNT(*) FROM card_text').fetchone()[0]

    # Palettes, similar cards and tags from compute_artwork.py output.
    pal_ok = tags_ok = False
    if a.artwork and not fixture and a.artwork.exists():
        import numpy as np
        img_cards = defaultdict(list)
        for cid, r in cards.items():
            if r[3] and r[2]: img_cards[r[2]].append(cid)

        ids, P = chunks(a.artwork, 'pal')
        pos = {i: k for k, i in enumerate(ids)}
        db.execute('DELETE FROM palettes'); db.execute('DELETE FROM card_colors')
        have = 0
        for iid, cl in img_cards.items():
            k = pos.get(iid)
            if k is None: continue
            have += 1
            named = defaultdict(float)
            for rank, (r, g, b, w) in enumerate(P[k]):
                for c in cl:
                    db.execute('INSERT INTO palettes VALUES (?,?,?,?)', (c, rank, '%02x%02x%02x' % (int(r), int(g), int(b)), float(w)))
                named[color_name(r, g, b)] += float(w)
            for c in cl:
                db.executemany('INSERT INTO card_colors VALUES (?,?,?)', [(c, n, w) for n, w in named.items() if w >= 0.12])
        ev['palette_pictures'] = have; ev['exact_pictures'] = len(img_cards)
        pal_ok = have == len(img_cards)

        # One embedding stands for a painting, so every print of it gets the same neighbours: other paintings, each shown
        # by its first print in the reader's language where there is one.
        ids, E = chunks(a.artwork, 'emb')
        art_of = {cid: r[1] or r[2] for cid, r in cards.items() if r[3] and r[2]}
        by_art = defaultdict(list)
        for cid in sorted(art_of, key=lambda c: (cards[c][5] or '', c)): by_art[art_of[cid]].append(cid)
        pos = {i: k for k, i in enumerate(ids)}
        rows = [(pos[p], art) for art, p in sorted((art, min(cards[c][2] for c in cl)) for art, cl in by_art.items()) if p in pos]   # the picture compute_artwork.py took for it
        lang = lambda c: c.split('/')[0]
        first = {(art, l): next((c for c in cl if lang(c) == l), cl[0]) for art, cl in by_art.items() for l in ('english', 'japanese')}
        pics = [ids[k] for k, _ in rows]; arts = [art for _, art in rows]; E = E[[k for k, _ in rows]]
        db.execute('DELETE FROM similar')
        for b0 in range(0, len(arts), 2048):
            S = E[b0:b0 + 2048] @ E.T
            top = np.argpartition(-S, 14, axis=1)[:, :14]
            for i, cand in enumerate(top):
                art = arts[b0 + i]
                near = [(arts[j], float(S[i, j])) for j in cand[np.argsort(-S[i, cand])] if arts[j] != art and pics[j] != pics[b0 + i]][:12]
                for c in by_art[art]:
                    db.executemany('INSERT INTO similar VALUES (?,?,?,?)', [(c, first[o, lang(c)], r, sc) for r, (o, sc) in enumerate(near)])
        ev['similar_cards'] = db.execute('SELECT COUNT(DISTINCT card_id) FROM similar').fetchone()[0]
        ev['exact_cards'] = len(art_of)
        sim_ok = ev['similar_cards'] >= 0.99 * ev['exact_cards']

        review = load(a.tag_review) if a.tag_review and a.tag_review.exists() else {}
        db.execute('DELETE FROM card_tags'); db.execute('DELETE FROM tag_info')
        if a.text_model:
            score = tag_scores(E, a.text_model, a.tokenizer)
            objects = {i for i, in db.execute(NO_SCENE)}
            score[[i in objects for i in pics]] = -1
            for ti, (tag, grp, label, _) in enumerate(TAGS):
                r = review.get(tag) or {}
                ok = r.get('precision', 0) >= 0.8
                db.execute('INSERT INTO tag_info VALUES (?,?,?,?,?)', (tag, grp, label, r.get('precision'), 1 if ok else 0))
                if not ok: continue
                for k in np.nonzero(score[:, ti] >= r['threshold'])[0]:
                    db.executemany('INSERT INTO card_tags VALUES (?,?,?)', [(c, tag, float(score[k, ti])) for c in by_art[arts[k]]])
            tags_ok = db.execute('SELECT COUNT(*) FROM tag_info WHERE reviewed=1').fetchone()[0] > 0

    # Gates: open only on the evidence gathered above.
    n_cards = db.execute('SELECT COUNT(*) FROM cards').fetchone()[0]
    known = {r[0] for r in db.execute('SELECT id FROM cards')}
    scanned = sum(line.split('\t', 1)[0] in known for line in (a.scanner / 'prints.tsv').read_text(encoding='utf-8').split('\n')) if a.scanner else 0
    pieces_ok = db.execute("""SELECT COUNT(*) FROM pieces p WHERE (SELECT COUNT(*) FROM pieces q WHERE q.group_key=p.group_key)
                              < (LENGTH(p.group_key) - LENGTH(REPLACE(p.group_key, ',', '')) + 1)""").fetchone()[0] == 0
    gates = {
        'artists': (ev['artists'] > 0, f"{ev['artists']} artists from CardCorpus artists data, each with every credited card."),
        'cameos': (ev['cameo_cards'] > 0, f"Community-documented cameos from TCGdex on {ev['cameo_source_cards']} cards, carried to every print of the same artwork ({ev['cameo_cards']} cards). Not every cameo in the hobby is documented yet."),
        'connecting_art': (pieces_ok, 'Cards printed in pieces (LEGEND, V-UNION and others) from CardCorpus; every group complete.' if pieces_ok else 'Some piece groups are incomplete.'),
        'family_tree': (n_links > 0 and snapshot_ok, f"{n_links} reprint, counterpart and parallel links from CardCorpus paintings at the catalog's own snapshot."),
        'history_museum': (ev['distributions'] > 0, f"{ev['distributions']} documented distributions, their series and CardCorpus curated collections."),
        'prices': (True, 'Live from prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR) with the date of each price; nothing shown when unavailable.'),
        'set_logos': (marks_missing == 0 and a.marks is not None, 'Every logo and symbol the source publishes for EN/JA sets is present; sets without one use their name.'),
        'visual_similarity': (sim_ok, 'Nearest neighbours by SigLIP 2 embedding of the illustration, one per painting, excluding the same artwork.'),
        'palette_search': (pal_ok, 'Five-colour palette of each illustration, computed from the local pictures.'),
        'artwork_explorer': (tags_ok, 'Automatic tags from the SigLIP 2 image model; only tags whose precision was hand-checked at 80% or more are shown.'),
        # Opened by what tools/scanner-check measured with the app's own code on real photos (docs/SCANNER_RESEARCH.md).
        'scanner': (scanned > 0, f'CardCorpus Scanner, run by the app itself: the exact printing first for 97.2% of 1,290 labelled photos. It knows {scanned:,} of the {n_cards:,} cards; the others share a known card\'s artwork or can be picked by hand.'
                    if scanned else 'This catalog was built without the scanner files.'),
    }
    for g, (ok, reason) in gates.items():
        db.execute('UPDATE gates SET enabled=?, reason=?, evidence=? WHERE section=?', (1 if (ok and not fixture) else 0, reason, json.dumps(ev), g))
    db.executescript(INDEXES)
    db.execute("INSERT OR REPLACE INTO meta VALUES ('enriched_with', ?)", (json.dumps({'cardcorpus_tag': a.release, 'tcgdex': bool(a.tcgdex), 'artwork': bool(a.artwork)}),))
    db.execute("INSERT OR REPLACE INTO meta VALUES ('source_release', ?)", (a.release,))
    db.commit()
    assert db.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'
    db.execute('VACUUM'); db.close()
    print(json.dumps(ev, indent=1)); print({g: ok for g, (ok, _) in gates.items()})


if __name__ == '__main__':
    sys.exit(main())
