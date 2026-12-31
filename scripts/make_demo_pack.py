#!/usr/bin/env python3
"""A demo catalog for screenshots: the committed fixture's metadata with generated pictures.

The fixture has no pictures, so screenshots of it can't show how the app looks with artwork. This draws made-up
landscapes and shapes for every card, set and Pokémon (no scans, nothing downloaded) and opens every section but
the scanner. CI only: the output is never committed, published or installed on a phone.

    python3 scripts/make_demo_pack.py --out /tmp/demo [--sets DIR]

--sets: a folder with eras.json, english.json and japanese.json from the CardCorpus dataset (CC BY 4.0). Adds every real
era and set by name, so the home page can be photographed at its real length. A set gets a drawn wordmark only where the
source publishes a logo, so the sets without one show as they do on a phone.
"""
import argparse, colorsys, hashlib, json, math, os, pathlib, random, shutil, sqlite3, sys, unicodedata
from concurrent.futures import ProcessPoolExecutor
from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'pipeline'))
import artwork_tables  # noqa: E402
W, H = 400, 559
HUES = {'grass': 118, 'fire': 14, 'water': 212, 'electric': 48, 'psychic': 322, 'fighting': 24, 'poison': 285, 'ground': 36, 'rock': 42,
        'bug': 76, 'ghost': 262, 'dragon': 236, 'normal': 38, 'fairy': 334, 'ice': 190, 'steel': 205, 'dark': 230, 'flying': 200}
NAMED = {'red': (219, 46, 46), 'orange': (242, 140, 33), 'yellow': (247, 212, 51), 'green': (64, 166, 77), 'teal': (33, 158, 158), 'blue': (46, 102, 217),
         'purple': (128, 77, 191), 'pink': (240, 128, 179), 'brown': (128, 84, 51), 'black': (26, 26, 26), 'white': (245, 245, 245), 'gray': (140, 140, 140)}
# The colours and scenes of the artwork explorer. The drawn pictures don't show these scenes: they stand for the pages' length.
ART_COLORS = {'red': 'DB2E2E', 'orange': 'F28A21', 'yellow': 'F7D333', 'lime': 'A4CF4A', 'green': '2F9E49', 'teal': '1F9E9E', 'sky': '6FBDF2', 'blue': '2E66D9',
              'purple': '7446B8', 'lilac': 'BFA8E6', 'pink': 'F27FB2', 'brown': '80543A', 'cream': 'F1E3C2', 'white': 'F6F6F8', 'gray': '8C8F96', 'black': '1B1B20'}
SCENES = [s for s in artwork_tables.SCENES if s[0] not in ('prism', 'gold')]
TAGS = [('demo-sunset', 'Setting', 'Sunset'), ('demo-night', 'Setting', 'Night sky'), ('demo-hills', 'Setting', 'Hills'), ('demo-close', 'Composition', 'Close-up')]


def rgb(h, s, v):
    return tuple(int(255 * c) for c in colorsys.hsv_to_rgb((h % 360) / 360, max(0, min(1, s)), max(0, min(1, v))))


def scene(size, hue, seed):
    """Sky, sun, three ridges and a round creature, all from one hue family."""
    r = random.Random(seed); w, h = size
    night = r.random() < 0.3
    top, low = (rgb(hue + r.uniform(-30, 30), 0.75, 0.28), rgb(hue + 25, 0.6, 0.72)) if night else (rgb(hue + r.uniform(-45, 45), 0.42, 0.97), rgb(hue + 20, 0.16, 1))
    grad = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / h
        grad.putpixel((0, y), tuple(int(a + (b - a) * t) for a, b in zip(top, low)))
    im = grad.resize((w, h)); d = ImageDraw.Draw(im, 'RGBA')
    if night:
        for _ in range(60):
            x, y = r.uniform(0, w), r.uniform(0, h * .6); d.ellipse([x, y, x + 2.5, y + 2.5], fill=(255, 255, 255, 200))
    sx, sy, sr = r.uniform(.15, .85) * w, r.uniform(.12, .4) * h, r.uniform(.1, .2) * w
    for k in (2.2, 1.6, 1): d.ellipse([sx - sr * k, sy - sr * k, sx + sr * k, sy + sr * k], fill=(255, 250, 225, 60 if k > 1 else 240))
    for i in range(3):
        base, amp, ph, fr = h * (.55 + .14 * i), h * .07, r.uniform(0, 6), r.uniform(1.2, 3)
        pts = [(x, base + amp * math.sin(ph + fr * x / w * 6.28) + amp * .4 * math.sin(ph * 2 + 9 * x / w)) for x in range(0, w + 8, 8)]
        d.polygon(pts + [(w, h), (0, h)], fill=rgb(hue + 14 * i - 14, .5 + .12 * i, (.42 if night else .82) - .13 * i))
    # creature
    cx, cy, cr = w * r.uniform(.38, .62), h * r.uniform(.52, .62), min(w, h) * r.uniform(.24, .33)
    body = rgb(hue + r.choice([0, 0, 160, 40]), r.uniform(.55, .85), .95); dark = tuple(int(c * .62) for c in body)
    ear = r.choice(['point', 'round', 'fin'])
    for s in (-1, 1):
        ex = cx + s * cr * .62
        if ear == 'point': d.polygon([(ex - cr * .28, cy - cr * .6), (ex + cr * .28, cy - cr * .6), (ex + s * cr * .32, cy - cr * 1.65)], fill=dark)
        elif ear == 'round': d.ellipse([ex - cr * .36, cy - cr * 1.32, ex + cr * .36, cy - cr * .6], fill=dark)
        else: d.polygon([(cx + s * cr * .8, cy - cr * .3), (cx + s * cr * 1.75, cy - cr * .75), (cx + s * cr * .8, cy + cr * .35)], fill=dark)
    d.ellipse([cx - cr, cy - cr, cx + cr, cy + cr], fill=body)
    d.ellipse([cx - cr * .62, cy - cr * .05, cx + cr * .62, cy + cr * .95], fill=(255, 250, 235, 215))
    for s in (-1, 1):
        ex, ey, er = cx + s * cr * .4, cy - cr * .28, cr * .15
        d.ellipse([ex - er, ey - er * 1.3, ex + er, ey + er * 1.3], fill=(28, 26, 40)); d.ellipse([ex - er * .1, ey - er * .9, ex + er * .55, ey - er * .2], fill=(255, 255, 255))
        d.ellipse([ex + s * cr * .2 - er, ey + cr * .28, ex + s * cr * .2 + er, ey + cr * .5], fill=(255, 120, 110, 150))
    d.arc([cx - cr * .16, cy - cr * .16, cx + cr * .16, cy + cr * .1], 20, 160, fill=(28, 26, 40), width=max(2, int(cr * .05)))
    return im, night


def plain(t): return unicodedata.normalize('NFKD', t).encode('ascii', 'ignore').decode()   # the built-in font has no accents


def font(px): return ImageFont.load_default(size=px)


def card(job):
    path, name, number, hue, kind, full, seed, tint = job; name = plain(name)
    if kind == 'energy':
        im = Image.new('RGB', (W, H), rgb(hue, .55, .95)); d = ImageDraw.Draw(im, 'RGBA')
        for i in range(24):
            a = i * math.pi / 12; d.polygon([(W / 2, H / 2), (W / 2 + 700 * math.cos(a), H / 2 + 700 * math.sin(a)), (W / 2 + 700 * math.cos(a + .13), H / 2 + 700 * math.sin(a + .13))], fill=(255, 255, 255, 40))
        d.ellipse([W / 2 - 105, H / 2 - 105, W / 2 + 105, H / 2 + 105], fill=rgb(hue, .85, .7), outline=(255, 255, 255), width=8); d.text((24, 20), name, font=font(26), fill=(30, 25, 40)); night = False
    elif full:
        im, night = scene((W, H), hue, seed); d = ImageDraw.Draw(im, 'RGBA')
        d.text((25, 21), name, font=font(28), fill=(255, 255, 255), stroke_width=2, stroke_fill=(25, 22, 40))
        for i, wd in enumerate((250, 300, 210)): d.rounded_rectangle([26, 440 + i * 24, 26 + wd, 448 + i * 24], 4, fill=(255, 255, 255, 205))
        d.rounded_rectangle([6, 6, W - 7, H - 7], 16, outline=(255, 255, 255, 170), width=3)
    else:
        border = (247, 211, 78) if kind == 'pokemon' else (206, 210, 220)
        im = Image.new('RGB', (W, H), border); d = ImageDraw.Draw(im, 'RGBA')
        d.rounded_rectangle([18, 18, W - 18, H - 18], 8, fill=rgb(hue, .3 if kind == 'pokemon' else .08, .97))
        art, night = scene((W - 68, 226), hue, seed); im.paste(art, (34, 62)); d.rectangle([32, 60, W - 33, 289], outline=(170, 140, 60), width=4)
        d.text((34, 25), name, font=font(24), fill=(30, 25, 40))
        for i, wd in enumerate((300, 270, 0, 310, 240, 285)):
            if wd: d.rounded_rectangle([38, 322 + i * 26, 38 + wd, 330 + i * 26], 4, fill=(40, 35, 55, 150))
    d.text((30, H - 39), number, font=font(15), fill=(30, 25, 40) if not full else (255, 255, 255))
    if tint: im = Image.blend(im, Image.new('RGB', im.size, tint), .10)
    p = pathlib.Path(path); p.parent.mkdir(parents=True, exist_ok=True); im.save(p, quality=84)
    small = im.crop((30, 60, W - 30, 300)).resize((40, 28)).quantize(5).convert('RGB')
    cols = sorted(small.getcolors(1200), reverse=True)[:5]; total = sum(n for n, _ in cols)
    return [('%02X%02X%02X' % c, n / total) for n, c in cols], night


def species_art(job):
    path, hue, seed = job
    r = random.Random(seed); im = Image.new('RGBA', (320, 320)); d = ImageDraw.Draw(im)
    body = rgb(hue, r.uniform(.5, .85), .95); dark = tuple(int(c * .65) for c in body); cx, cy, cr = 160, 180, 104
    for s in (-1, 1):
        if seed % 3 == 0: d.polygon([(cx + s * 30, cy - 70), (cx + s * 92, cy - 50), (cx + s * 105, cy - 168)], fill=dark)
        elif seed % 3 == 1: d.ellipse([cx + s * 66 - 40, cy - 142, cx + s * 66 + 40, cy - 55], fill=dark)
        else: d.polygon([(cx + s * 80, cy - 30), (cx + s * 155, cy - 90), (cx + s * 85, cy + 40)], fill=dark)
        d.ellipse([cx + s * 45 - 26, cy + 82, cx + s * 45 + 26, cy + 122], fill=dark)
    d.ellipse([cx - cr, cy - cr, cx + cr, cy + cr], fill=body); d.ellipse([cx - 62, cy - 6, cx + 62, cy + 98], fill=(255, 250, 235, 225))
    for s in (-1, 1): d.ellipse([cx + s * 40 - 14, cy - 48, cx + s * 40 + 14, cy - 12], fill=(28, 26, 40)); d.ellipse([cx + s * 40 - 2, cy - 42, cx + s * 40 + 8, cy - 32], fill='white')
    p = pathlib.Path(path); p.parent.mkdir(parents=True, exist_ok=True); im.save(p)


def set_marks(job):
    out, sid, name, hue, logo, symbol = job
    d0 = out / 'images' / 'sets'; d0.mkdir(parents=True, exist_ok=True); slug = sid.replace('/', '-')
    words = plain(name).replace('(Base Set)', '').strip().split(); mid = math.ceil(len(words) / 2); lines = [' '.join(words[:mid]), ' '.join(words[mid:])] if len(words) > 1 else words
    im = Image.new('RGBA', (900, 380)); d = ImageDraw.Draw(im)
    size = min(120, int(120 * 860 / max(font(120).getlength(l) for l in lines)))
    for i, l in enumerate(lines): d.text((450, 110 + 150 * i if len(lines) > 1 else 190), l, font=font(size), anchor='mm', fill=rgb(hue, .35, 1), stroke_width=12, stroke_fill=rgb(hue, .8, .35))
    if logo: im.crop(im.getbbox()).save(d0 / f'{slug}-logo.png')
    s = Image.new('RGBA', (120, 120)); d = ImageDraw.Draw(s); d.regular_polygon((60, 60, 54), 3 + len(name) % 5, fill=rgb(hue, .8, .35)); d.ellipse([42, 42, 78, 78], fill='white')
    if symbol: s.save(d0 / f'{slug}-symbol.png')
    return f'images/sets/{slug}-logo.png' if logo else None, f'images/sets/{slug}-symbol.png' if symbol else None, sid


def sample_text(db, cards):
    """Made-up card text in the pack's own form: nothing here is what a real card says."""
    db.execute('CREATE TABLE IF NOT EXISTS card_text(card_id TEXT PRIMARY KEY, hp INTEGER, checked TEXT NOT NULL, body TEXT NOT NULL)')
    tcg = {'fire': 'Fire', 'water': 'Water', 'ice': 'Water', 'grass': 'Grass', 'bug': 'Grass', 'electric': 'Lightning', 'psychic': 'Psychic', 'ghost': 'Psychic', 'fighting': 'Fighting',
           'rock': 'Fighting', 'ground': 'Fighting', 'dark': 'Darkness', 'poison': 'Darkness', 'steel': 'Metal', 'dragon': 'Dragon'}
    for n, (cid, name, kind, t) in enumerate(cards):
        ja = cid.startswith('japanese/'); e = tcg.get(t, 'Colorless')
        if kind == 'pokemon':
            body = {'name': name, 'kind': kind, 'stage': 'Stage 1', 'evolvesFrom': 'みほん' if ja else 'a sample Pokémon', 'types': [e],
                    'abilities': [{'label': '特性' if ja else 'Ability', 'name': 'みほんのとくせい' if ja else 'Sample Ability', 'text': f'これは みほんの テキスト。{{{e}}}エネルギーを1枚 つける。' if ja else f'Placeholder words. Once during your turn, you may attach a {{{e}}} Energy card to this Pokémon.'}],
                    'attacks': [{'label': None, 'cost': ['Colorless'], 'name': 'みほんのワザ' if ja else 'Sample Tap', 'damage': '20', 'text': ''},
                                {'label': None, 'cost': [e, e, 'Colorless'], 'name': 'おおきなワザ' if ja else 'Placeholder Storm', 'damage': '120+', 'text': 'みほんの せつめい。' if ja else f'This attack does 10 more damage for each {{{e}}} Energy attached. Not a real card text.'}],
                    'weakness': [{'type': 'Water' if e != 'Water' else 'Lightning', 'value': '×2'}], 'retreat': 1 + n % 3, 'flavor': 'みほんの ずかん せつめい。' if ja else 'Placeholder flavor text, made up for screenshots.'}
        else: body = {'name': name, 'kind': kind, 'subtype': 'Item' if kind == 'trainer' else 'Basic Energy', 'effect': ['Placeholder text for a card without attacks.']}
        db.execute('INSERT INTO card_text VALUES (?,?,?,?)', (cid, 60 + n % 12 * 10 if kind == 'pokemon' else None, 'source' if ja else 'agreed', json.dumps(body, ensure_ascii=False)))


def real_sets(db, folder):
    """Every era and set the catalog has on a phone. The newest expansion of an era without cards borrows a few, for its colours."""
    pos = {e['id']: e['position'] for e in json.loads((folder / 'eras.json').read_text('utf-8'))['eras']}
    have = {s for s, in db.execute('SELECT id FROM sets')}; lit = {e for e, in db.execute('SELECT era_id FROM sets')}
    cols = [c[1] for c in db.execute('PRAGMA table_info(cards)')]; pool = db.execute("SELECT * FROM cards WHERE card_type='pokemon' ORDER BY sort").fetchall()
    n, newest = 0, {}
    for cat, lang in (('english', 'en'), ('japanese', 'ja')):
        for s in json.loads((folder / f'{cat}.json').read_text('utf-8'))['sets']:
            n += 1; era = s['era']; day = (s.get('released') or {}).get('date') or ''
            if s['id'] in have: db.execute('UPDATE sets SET sort=? WHERE id=?', (n, s['id'])); continue
            db.execute('INSERT INTO sets VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', (s['id'], cat, lang, s['name'], s.get('englishName') or s['name'], era['id'], era['name'],
                       s.get('type'), s.get('printedTotal'), s.get('cardCount'), day, s.get('code'), s.get('logo'), s.get('symbol'), n))
            db.execute('INSERT INTO set_info VALUES (?,NULL,?,NULL,NULL)', (s['id'], pos.get(era['id'])))
            if s.get('type') == 'expansion' and era['id'] not in lit: newest[era['id']] = (s['id'], lang, day)
    for k, (sid, lang, day) in enumerate(newest.values()):
        for i in range(6):
            c = dict(zip(cols, pool[(k * 41 + i * 13) % len(pool)]))
            c.update(id=f'{sid}/{i + 1}', set_id=sid, local_id=str(i + 1), language=lang, number=str(i + 1), painting_id=None, released_sort=day, sort=900000 + k * 10 + i)
            db.execute(f"INSERT INTO cards ({','.join(cols)}) VALUES ({','.join('?' * len(cols))})", [c[x] for x in cols])


def channels(hx): return [int(hx[j:j + 2], 16) for j in (0, 2, 4)]


def artwork(db, cards, made, byid, first):
    """What the app knows about illustrations, for the drawn ones: the explorer, the blind gallery and the composer need it."""
    rows = {t: [] for t in artwork_tables.TABLES}; ids, looks = {}, {}
    langs = dict(db.execute('SELECT id, language FROM cards')); covers = {}
    for cid, name, number, rarity, kind, iid, pid in cards:
        pal, night = made[byid[iid][1]]; key = pid or 'c:' + cid; full = byid[iid][2]
        if kind != 'energy': rows['art_crops'].append((cid, 22, 112, 956, 650) if full else (cid, 85, 112, 830, 403))
        a = ids.get(key)
        if a is None:
            n = len(ids) + 1; r = random.Random(n * 7919); a = ids[key] = {'id': n, 'key': key, 'en': None, 'ja': None, 'n': 0, 'dex': first.get(cid, 0), 'pal': pal}
            a['kind'] = kind if kind in ('pokemon', 'energy') else ('people', 'items', 'places')[n % 3]
            hsv = [colorsys.rgb_to_hsv(*(c / 255 for c in channels(hx))) + (wt,) for hx, wt in pal]
            a['light'] = round(100 * sum(v * wt for _, _, v, wt in hsv)); a['vivid'] = round(100 * sum(sat * v * wt for _, sat, v, wt in hsv))
            near = {}
            for hx, wt in pal:
                nm = min(ART_COLORS, key=lambda q: sum((x - y) ** 2 for x, y in zip(channels(ART_COLORS[q]), channels(hx)))); near[nm] = near.get(nm, 0) + wt
            top = max(near.values())
            for nm, wt in near.items():
                if wt >= .12: rows['art_colors'].append((nm, n, round(wt, 3), int(wt >= .3 or wt == top)))
            a['colors'] = [nm for nm, wt in near.items() if wt == top]
            a['tags'] = [] if kind == 'energy' else r.sample([t for t, _, _ in SCENES if t not in ('night', 'sunset')], 3) + ['night' if night else 'sunset']
            for t in a['tags']: rows['art_tags'].append((t, n, round(r.uniform(.6, 1), 3), int(r.random() < .8)))
            looks.setdefault((a['dex'], a['kind']), []).append(n)
        a['n'] += 1
        if a[langs[cid]] is None: a[langs[cid]] = cid
        for k in ['c:' + c for c in a['colors']] + a['tags']: covers.setdefault((k, langs[cid]), cid)
    for a in ids.values():
        mine = looks[(a['dex'], a['kind'])]; rest = [n for (d, k), l in looks.items() if k == a['kind'] and d != a['dex'] for n in l[:1]]
        near = [n for n in mine if n != a['id']][:5] + rest[a['id'] % 50:a['id'] % 50 + 9]
        rows['arts'].append((a['id'], a['key'], a['id'], a['dex'], a['light'], a['vivid'], a['n'], a['kind'], a['en'], a['ja'],
                             ' '.join(f'{hx}:{round(100 * wt)}' for hx, wt in a['pal']), ' '.join(map(str, near[:12]))))
    rows['art_scenes'] = [(t, g, label, .94, covers.get((t, 'en')), covers.get((t, 'ja')), k) for k, (t, g, label) in enumerate(SCENES)]
    rows['art_color_info'] = [(c, covers.get(('c:' + c, 'en')), covers.get(('c:' + c, 'ja'))) for c in ART_COLORS]
    artwork_tables.write(db, rows)
    if bad := artwork_tables.check(db): raise SystemExit('demo artwork: ' + '; '.join(bad))


def connections(db, out):
    """Connecting cards of every kind, made up from the cards the demo pack has. The app takes a pack's own list before the one it brings along."""
    def some(set_id, n, skip=0): return [c for c, in db.execute("SELECT id FROM cards WHERE set_id=? AND card_type='pokemon' ORDER BY sort LIMIT ? OFFSET ?", (set_id, n, skip))]
    one, two, ja = 'english/base-set', 'english/scarlet-violet-151', 'japanese/pokemon-card-151'
    def rows(ids, across): return [ids[i:i + across] for i in range(0, len(ids), across)]
    def group(id, section, title, text, en=None, jp=None, marks=None):
        g = {'id': id, 'section': section, 'title': title, 'text': text}
        if marks: g['marks'] = marks
        if en: g['en'] = en
        if jp: g['ja'] = jp
        return g
    made = [group('D1', 'panorama', 'Demo panorama', 'Three drawn cards beside each other.', [some(two, 3, 20)], [some(ja, 3, 20)], ['joined']),
            group('D2', 'panorama', 'Demo pair', 'Two drawn cards beside each other.', [some(two, 2, 30)], None, ['joined']),
            group('D3', 'mosaic', 'Demo mosaic', 'Nine drawn cards in three rows.', rows(some(two, 9, 40), 3), None, ['joined']),
            group('D4', 'scene', 'Demo scene', 'Two cards of the same place.', [some(one, 2, 4)]),
            group('D5', 'story', 'Demo story', 'Four cards, one after the other.', [some(one, 4, 10)]),
            group('D6', 'callback', 'Demo callback', 'A new card that looks back at an old one.', [[some(one, 1, 1)[0], some(two, 1, 60)[0]]]),
            group('D7', 'theme', 'Demo theme', 'Eight cards that match.', rows(some(two, 8, 70), 4)),
            group('D8', 'scene', 'Demo scene from Japan', 'Only known with Japanese cards.', None, [some(ja, 2, 80)])]
    (out / 'connections.json').write_text(json.dumps(made, ensure_ascii=False))


def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--out', required=True, type=pathlib.Path); ap.add_argument('--sets', type=pathlib.Path)
    a = ap.parse_args(); out = a.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    shutil.copy(ROOT / 'PocketArchive/Resources/Fixture/catalog.sqlite', out / 'catalog.sqlite')
    db = sqlite3.connect(out / 'catalog.sqlite')
    db.execute("UPDATE meta SET value='0' WHERE key='fixture'"); db.execute("UPDATE meta SET value='Demo pictures' WHERE key='source'")
    db.execute("UPDATE gates SET enabled=1 WHERE section NOT IN ('scanner','prices')")
    if a.sets: real_sets(db, a.sets)
    types = {d: t.split(',')[0] for d, t in db.execute('SELECT dex, types FROM species')}
    first = {}
    for c, d in db.execute('SELECT card_id, dex FROM card_species ORDER BY dex DESC'): first[c] = d
    cards = db.execute('SELECT id, english_name, number, rarity, card_type, image_id, painting_id FROM cards ORDER BY sort').fetchall()
    jobs, byid, tints = [], {}, [None, (255, 120, 60), (80, 140, 255), (120, 220, 140), (220, 120, 255)]
    for cid, name, number, rarity, kind, iid, pid in cards:
        seed = int(hashlib.sha1((pid or cid).encode()).hexdigest()[:8], 16)
        hue = HUES[types[first[cid]]] if cid in first else (seed % 360 if kind == 'energy' else 210)
        full = kind == 'pokemon' and any(k in (rarity or '') for k in ('Illustration', 'Ultra', 'Art Rare', 'Hyper', 'Super'))
        ids = [i for i, in db.execute("SELECT DISTINCT image_id FROM variants WHERE card_id=? AND image_id IS NOT NULL AND image_id<>? ORDER BY sort", (cid, iid))]
        for n, i in enumerate([iid] + ids):
            if i in byid: continue
            byid[i] = (cid, len(jobs), full); jobs.append((str(out / f'images/cards/{i[:2]}/{i}.jpg'), name, number or '', hue, kind, full, seed, tints[n % 5]))
    with ProcessPoolExecutor(os.cpu_count()) as ex:
        made = list(ex.map(card, jobs, chunksize=16))
        list(ex.map(species_art, [(str(out / f'images/species/{d}.png'), HUES[t], d) for d, t in types.items()], chunksize=32))
        sets = db.execute('SELECT id, english_name, logo, symbol FROM sets ORDER BY sort').fetchall()
        marks = list(ex.map(set_marks, [(out, sid, name, (28 + n * 77) % 360, bool(logo), bool(symbol)) for n, (sid, name, logo, symbol) in enumerate(sets)], chunksize=16))
    for i in byid: db.execute("INSERT OR REPLACE INTO images VALUES (?,?,'demo','',0)", (i, f'images/cards/{i[:2]}/{i}.jpg'))
    db.execute("UPDATE cards SET image_exact=1 WHERE image_id IN (SELECT image_id FROM images)"); db.execute("UPDATE variants SET image_exact=1 WHERE image_id IN (SELECT image_id FROM images)")
    db.execute("UPDATE species SET artwork='images/species/' || dex || '.png'")
    db.executemany('UPDATE set_info SET logo_file=?, symbol_file=? WHERE set_id=?', marks)
    for tag, grp, label in TAGS: db.execute('INSERT INTO tag_info VALUES (?,?,?,0.9,1)', (tag, grp, label))
    sample_text(db, [(cid, name, kind, types.get(first.get(cid), 'normal')) for cid, name, _, _, kind, _, _ in cards])
    group = {}
    for cid, name, number, rarity, kind, iid, pid in cards:
        pal, night = made[byid[iid][1]]
        for k, (hx, wt) in enumerate(pal): db.execute('INSERT INTO palettes VALUES (?,?,?,?)', (cid, k, hx, wt))
        near = {}
        for hx, wt in pal:
            c = [int(hx[j:j + 2], 16) for j in (0, 2, 4)]; nm = min(NAMED, key=lambda q: sum((a - b) ** 2 for a, b in zip(NAMED[q], c))); near[nm] = near.get(nm, 0) + wt
        for nm, wt in near.items(): db.execute('INSERT INTO card_colors VALUES (?,?,?)', (cid, nm, wt))
        db.execute('INSERT INTO card_tags VALUES (?,?,?)', (cid, 'demo-night' if night else 'demo-sunset', .8)); db.execute('INSERT INTO card_tags VALUES (?,?,?)', (cid, 'demo-hills', .6))
        group.setdefault((types.get(first.get(cid)), kind), []).append(cid)
    for ids in group.values():
        for n, cid in enumerate(ids):
            for k, o in enumerate([ids[(n + s) % len(ids)] for s in range(1, min(13, len(ids)))]): db.execute('INSERT OR IGNORE INTO similar VALUES (?,?,?,?)', (cid, o, k, .9 - k * .01))
    artwork(db, cards, made, byid, first)
    quad = [c for c, in db.execute("SELECT id FROM cards WHERE set_id='english/scarlet-violet-151' ORDER BY sort LIMIT 6")]
    for n, cid in enumerate(quad): db.execute('INSERT INTO pieces VALUES (?,?,?,?)', (cid, 'v_union' if n < 4 else 'legend', n + 1 if n < 4 else n - 3, 'demo-a' if n < 4 else 'demo-b'))
    connections(db, out)
    db.commit(); db.execute('VACUUM'); db.close()
    print(f'{len(jobs)} card pictures, {len(types)} species, {sum(f.stat().st_size for f in out.rglob("*") if f.is_file()) // 1_000_000} MB in {out}')


if __name__ == '__main__':
    main()
