#!/usr/bin/env python3
"""Puts together what the app knows about illustrations (PocketArchive/Catalog/ArtStore.swift reads it): where each one
sits on its card, its colours, what it shows, which ones are the same drawing and which ones look alike.

    python pipeline/find_artwork.py …        where the illustration sits
    python pipeline/compute_artwork.py …     its colours and its embedding
    python pipeline/scenes.py learn …        what it shows
    python pipeline/build_artwork.py --catalog catalog.sqlite --derived derived --pictures <folder> --out artwork.sqlite [--into]

With --into the catalog gets these tables as well, and its discovery sections open: do that for a pack, after enrich_catalog.py.
The app carries a copy as PocketArchive/Resources/artwork.sqlite, for catalogs that don't bring the tables. It holds ids and
numbers only: no pictures, no card text.
"""
import argparse, collections, json, pathlib, sqlite3, sys
from multiprocessing import Pool
import numpy as np
import artwork_tables
from compute_artwork import COLORS, illustration
from scenes import CHECKED, LABELS, SCENES, Artworks

# From how much of the picture on a colour carries it. The quiet ones stand out sooner, or fill more before they do.
MAIN = {'lilac': .16, 'cream': .20, 'white': .20, 'pink': .22, 'purple': .22, 'teal': .24, 'lime': .24, 'gray': .40, 'black': .34, 'brown': .32}
CLEAR = .10                                  # enough to count when several colours are asked for together
NEAREST, OF_ONE_KIND = 12, 3                 # look-alikes kept, and how many of them may show the same Pokémon
# How close two colours are, so that an orange picture and a yellow one aren't strangers.
AKIN = (('red', 'orange', .4), ('orange', 'yellow', .4), ('yellow', 'lime', .4), ('lime', 'green', .5), ('green', 'teal', .4), ('teal', 'sky', .35),
        ('teal', 'blue', .3), ('sky', 'blue', .5), ('blue', 'purple', .4), ('purple', 'lilac', .5), ('lilac', 'pink', .4), ('pink', 'red', .35),
        ('brown', 'orange', .4), ('brown', 'red', .2), ('cream', 'yellow', .35), ('cream', 'white', .6), ('white', 'gray', .4), ('gray', 'black', .35), ('lilac', 'sky', .3))
# The artwork on the tile of each scene and color, chosen by eye.
COVERS = {
    'forest': 'panpour-levj', 'meadow': 'eevee-14h2', 'flowers': 'sprigatito-1equ', 'garden': 'chespin-20gw', 'river': 'dratini-a6rd', 'sea': 'wailmer-i4xp',
    'beach': 'slowpoke-yefm', 'underwater': 'tentacruel-tjte', 'mountains': 'dubwool-193x', 'cave': 'crystal-cave-xjdg', 'volcano': 'numel-1zui',
    'desert': 'helioptile-1hq6', 'snow': 'piplup-i3ht', 'highsky': 'taillow-20id', 'space': 'shining-jirachi-7dnc', 'town': 'pikachu-ejlt', 'stone': 'teddiursa-x6y4',
    'indoors': 'herdier-fx1x', 'machines': 'full-metal-lab-btfy', 'arena': 'lively-stadium-kmu1', 'bluesky': 'boltund-6ttw', 'sunset': 'lapras-ickn',
    'night': 'dragonair-nobb', 'moon': 'sneasel-zt1m', 'rain': 'fuecoco-xc17', 'storm': 'luxio-81zg', 'rainbow': 'skiploom-sxfc', 'blossom': 'rufflet-89z9',
    'autumn': 'fennekin-x74j', 'festival': 'festival-grounds-i8xj', 'sleeping': 'snorlax-3pxr', 'food': 'alcremie-nzpm', 'friends': 'plusle-ekne', 'crowd': 'starly-4uka',
    'person': 'charmeleon-de96', 'flying': 'talonflame-cyik', 'swimming': 'vaporeon-mucz', 'battle': 'raichu-isr1', 'spooky': 'spiritomb-ekl2',
    'closeup': 'dragonite-gx-7lpl', 'wide': 'mt-moon-68br', 'watercolor': 'ledyba-m7ub', 'crayon': 'cubone-u82q', 'flat': 'sandile-emmz', 'clay': 'bellossom-wj2l',
    'prism': 'raihan-77t9', 'gold': 'pikachu-vmax-9fib', 'black': 'umbreon-ktpi', 'blue': 'misty-s-tentacool-dwd4', 'brown': 'erika-s-paras-5boe',
    'cream': 'buneary-3o7m', 'gray': 'klink-z2q9', 'green': 'foongus-ihkj', 'lilac': 'ditto-qtmp', 'lime': 'treecko-4qqx', 'orange': 'charizard-vstar-jl17',
    'pink': 'mew-ex-xhos', 'purple': 'gastly-kr2v', 'red': 'blaine-s-growlithe-8xou', 'sky': 'oshawott-140k', 'teal': 'kirlia-toro', 'white': 'altaria-yza9',
    'yellow': 'ninetales-075a', '3d': 'pidove-6pqc',
}
SAME = pathlib.Path(__file__).with_name('same_drawings.json')     # what the comparison gets wrong, looked at pair by pair
SUBTYPES = {'Supporter': 'people', 'Stadium': 'places', 'Stadium Card': 'places', 'Item': 'items', 'Pokémon Tool': 'items', 'Technical Machine': 'items'}


# MARK: The same drawing under two names

def grey(file, box):
    import cv2
    cv2.setNumThreads(1)
    im = cv2.cvtColor(np.asarray(illustration(file, box)), cv2.COLOR_RGB2GRAY)
    return cv2.resize(im, None, fx=360 / max(im.shape), fy=360 / max(im.shape), interpolation=cv2.INTER_AREA)


def features(job):
    """What stands out in a picture, wherever it is, however large, and whatever its colours."""
    import cv2
    key, file, box = job
    points, d = cv2.SIFT_create(500, contrastThreshold=.02).detectAndCompute(grey(file, box), None)
    if d is None or len(points) < 8: return key, None
    return key, (np.array([p.pt for p in points], np.float32), (np.sqrt(d / np.maximum(d.sum(1, keepdims=True), 1e-6)) * 255).astype(np.uint8))


def lay_over(a, b):
    """The move, size and turn on which most points of two pictures agree, and the points that do."""
    import cv2
    if a is None or b is None: return None
    near = cv2.BFMatcher(cv2.NORM_L2).knnMatch(a[1].astype(np.float32), b[1].astype(np.float32), k=2)
    near = [m[0] for m in near if len(m) == 2 and m[0].distance < .78 * m[1].distance]
    if len(near) < 6: return None
    pa, pb = a[0][[m.queryIdx for m in near]], b[0][[m.trainIdx for m in near]]
    turn, fits = cv2.estimateAffinePartial2D(pa, pb, ransacReprojThreshold=5, maxIters=1500, confidence=.995)
    if turn is None or not .3 < np.hypot(turn[0, 0], turn[1, 0]) < 3.3: return None
    fits = fits.ravel().astype(bool)
    return turn, pa[fits], pb[fits]


def agree(pair):
    """How many points agree, and how much of the picture they cover: a label printed in the corner agrees too, but covers nothing."""
    a, b = FEATURES.get(pair[0]), FEATURES.get(pair[1])
    laid = lay_over(a, b)
    if laid is None: return 0, 0.
    def cover(p, every):
        lo, hi = np.percentile(p, [8, 92], axis=0)
        return float(((hi - lo) / np.maximum(every.max(0) - every.min(0), 1)).min())
    return len(laid[1]), max(cover(laid[1], a[0]), cover(laid[2], b[0]))


def lines(im):
    """Which way the lines of a picture run, however dark or light its two sides are, as strong as they are for their surroundings."""
    import cv2
    im = cv2.GaussianBlur(im.astype(np.float32), (0, 0), 1.6)
    x, y = cv2.Sobel(im, cv2.CV_32F, 1, 0), cv2.Sobel(im, cv2.CV_32F, 0, 1)
    m = np.hypot(x, y) + 1e-3
    strong = m / (m + cv2.GaussianBlur(m, (0, 0), 24) + 4) / m ** 2
    return cv2.GaussianBlur(np.dstack([(x * x - y * y) * strong, 2 * x * y * strong]), (0, 0), 2.2)


def middle(pair):
    """How well the lines agree in the middle (0 to 1) when one picture lies on the other. Eevee in eight costumes, two
    Unown and two professors stand before one backdrop, and most points agree; the figures don't."""
    import cv2
    laid = lay_over(FEATURES.get(pair[0]), FEATURES.get(pair[1]))
    if laid is None: return 0.
    a, b = GREY[pair[0]], GREY[pair[1]]
    size = b.shape[::-1]
    on = cv2.warpAffine(np.ones_like(a, np.float32), laid[0], size) > .5
    if not on.any(): return 0.
    va, vb = lines(cv2.warpAffine(a, laid[0], size, flags=cv2.INTER_AREA, borderMode=cv2.BORDER_REPLICATE)), lines(b)
    maps = [(va * vb).sum(2) * on, (va ** 2).sum(2) * on, (vb ** 2).sum(2) * on, on]
    ys, xs = np.where(on)
    rows, columns = np.linspace(ys.min(), ys.max() + 1, 9).astype(int), np.linspace(xs.min(), xs.max() + 1, 11).astype(int)
    parts = lambda m: np.array([[m[r:s, c:d].sum() for c, d in zip(columns, columns[1:])] for r, s in zip(rows, rows[1:])], float)
    dot, ea, eb, covered = map(parts, maps)
    y, x = np.mgrid[0:8, 0:10]
    weight = np.sqrt(ea * eb) * np.exp(-(((y + .5) / 8 - .5) / .26) ** 2 - (((x + .5) / 10 - .5) / .26) ** 2)
    weight[covered < .5 * np.outer(np.diff(rows), np.diff(columns))] = 0
    return float((dot / np.sqrt(ea * eb + 1e-6) * weight).sum() / max(weight.sum(), 1e-6))


FEATURES, GREY = {}, {}


def same_drawings(arts, who, files, cache):
    """Groups of artworks that are one drawing: another crop, foil, background or print of it. {key: first key}"""
    known = json.loads(cache.read_text()) if cache.exists() else {}
    seen = json.loads(SAME.read_text())
    alike = {frozenset(p) for p in seen['same']}
    side = [{k: n for n, group in enumerate(groups) for k in group} for groups in seen['apart']]
    pairs = []
    for mine in who.values():
        if len(mine) < 2: continue
        s = arts.vectors[mine] @ arts.vectors[mine].T
        a, b = np.triu_indices(len(mine), 1)
        pairs += [(float(s[i, j]), arts.keys[mine[i]], arts.keys[mine[j]]) for i, j in zip(a, b) if s[i, j] > .62]
    new = [(a, b) for _, a, b in pairs if f'{a} {b}' not in known]
    if new:
        jobs = [(k, files(arts.pictures[arts.at[k]]), arts.boxes[arts.at[k]]) for k in sorted({k for p in new for k in p})]
        with Pool(4) as pool: FEATURES.update(pool.imap_unordered(features, jobs, chunksize=64))
        with Pool(4) as pool: known.update({f'{a} {b}': r for (a, b), r in zip(new, pool.map(agree, new, chunksize=200))})
        cache.write_text(json.dumps(known))
    def points_agree(likeness, a, b):
        n, cover = known[f'{a} {b}'][:2]
        return likeness > .95 or (n >= 12 and cover >= .25)
    pairs = [(a, b) for p in pairs if points_agree(*p) for a, b in [p[1:]]]
    new = [(a, b) for a, b in pairs if len(known[f'{a} {b}']) < 3]
    if new:
        jobs = [(k, files(arts.pictures[arts.at[k]]), arts.boxes[arts.at[k]]) for k in sorted({k for p in new for k in p})]
        with Pool(4) as pool:
            FEATURES.update(pool.imap_unordered(features, jobs, chunksize=64))
            GREY.update(zip((j[0] for j in jobs), pool.starmap(grey, [j[1:] for j in jobs], chunksize=64)))
        with Pool(4) as pool:
            for (a, b), m in zip(new, pool.map(middle, new, chunksize=20)): known[f'{a} {b}'] = [*known[f'{a} {b}'], round(m, 3)]
        cache.write_text(json.dumps(known))
    first = {}
    def root(k):
        while first.get(k, k) != k: k = first[k]
        return k
    for a, b in pairs:
        if any(a in s and b in s and s[a] != s[b] for s in side): continue
        if known[f'{a} {b}'][2] >= .73 or frozenset((a, b)) in alike:
            a, b = sorted((root(a), root(b)), key=arts.at.get)
            first[b] = a
    return {k: root(k) for k in arts.keys}


# MARK: Kinds, colours, look-alikes, scenes

def kinds(db, arts, cards):
    """Pokémon and Energy as printed. Trainer cards by their printed kind too; old ones that only say "Trainer" by what the
    picture has in common with the others (98.6% right on cards whose kind is printed)."""
    import torch
    printed = {}
    for card, body in db.execute("SELECT t.card_id, t.body FROM card_text t JOIN cards c ON c.id=t.card_id WHERE c.card_type='trainer'"):
        printed[card] = SUBTYPES.get(json.loads(body).get('subtype'))
    out, ask = {}, []
    for key, mine in cards.items():
        kind = mine[0]['type']
        if kind != 'trainer': out[key] = kind if kind in ('pokemon', 'energy') else 'items'; continue
        named = collections.Counter(filter(None, (printed.get(c['id']) for c in mine))).most_common(1)
        if named: out[key] = named[0][0]
        else: ask.append(key)
    names = ['people', 'places', 'items']
    E = torch.tensor(arts.vectors * 8)
    known = [(arts.at[k], names.index(v)) for k, v in out.items() if v in names and k in arts.at and cards[k][0]['type'] == 'trainer']
    X, y = E[[n for n, _ in known]], torch.tensor([v for _, v in known])
    W, b = torch.zeros(X.shape[1], 3, requires_grad=True), torch.zeros(3, requires_grad=True)
    opt = torch.optim.LBFGS([W, b], max_iter=60, line_search_fn='strong_wolfe')
    def step():
        opt.zero_grad()
        loss = torch.nn.functional.cross_entropy(X @ W + b, y) + 1e-3 * (W * W).sum()
        loss.backward()
        return loss
    opt.step(step)
    for k in ask: out[k] = names[int((E[arts.at[k]] @ W + b).argmax())] if k in arts.at else 'items'
    return out


def lookalikes(arts, look, kind, dex, hue, tone):
    """The nearest artworks by what they show and by their colours, never the same drawing, never one Pokémon all along."""
    akin = np.eye(len(COLORS), dtype=np.float32)
    for a, b, v in AKIN: akin[COLORS.index(a), COLORS.index(b)] = akin[COLORS.index(b), COLORS.index(a)] = v
    unit = lambda m: m / np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-9)
    paint = unit(np.concatenate([unit(np.sqrt(hue @ akin)), (tone - tone.mean(0)) * 1.2], 1)).astype(np.float32)
    energy = np.array([kind[k] == 'energy' for k in arts.keys])
    looks, out = np.array([look[k] for k in arts.keys]), {}
    for start in range(0, len(arts.keys), 1024):
        s = arts.vectors[start:start + 1024] @ arts.vectors.T + .35 * paint[start:start + 1024] @ paint.T
        for i, row in enumerate(s):
            n = start + i
            row[energy if not energy[n] else ~energy] = -9
            some = np.argpartition(-row, 160)[:160]
            picked, seen, count = [], {looks[n]}, collections.Counter()
            for m in some[np.argsort(-row[some])]:
                if looks[m] in seen or row[m] < 0 or (dex[m] and count[dex[m]] >= OF_ONE_KIND): continue
                seen.add(looks[m]); count[dex[m]] += 1; picked.append(int(m))
                if len(picked) == NEAREST: break
            out[n] = picked
    return out


def scene_rows(derived, kind):
    """(scene, artwork) -> strength and whether it is sure. What was looked at counts as seen; the rest goes by how far down
    the ranking pictures nobody had seen were still right. A label isn't passed on to other prints of the same drawing: a
    rainbow foil print and its plain twin share the lines, not the colors."""
    z = np.load(derived / 'scenes.npz')
    keys, labels, out = list(map(str, z['keys'])), json.loads(LABELS.read_text()), {}
    for c, (scene, (sure, may, _)) in enumerate(SCENES.items()):
        s, said = z['score'][:, c], {k: word for word in ('yes', 'maybe', 'no') for k in labels[scene][word]}
        for rank, n in enumerate(np.argsort(-s)):
            k, strength, word = keys[n], float(1 / (1 + np.exp(-np.clip(s[n], -30, 30) / 2))), said.get(keys[n])
            if word == 'yes': out[scene, k] = (max(strength, .4), 1)
            elif word == 'maybe': out[scene, k] = (min(strength, .6), 0)
            elif word is None and s[n] > -50 and rank < may and (scene != 'battle' or kind[k] == 'pokemon'): out[scene, k] = (strength, int(rank < sure))
    return out


# MARK: All of it

def put_into(catalog, tables):
    """The tables again, inside the catalog. A section opens only when every picture is covered by what it needs."""
    db = sqlite3.connect(catalog)
    db.executescript(''.join(f'DROP TABLE IF EXISTS {t};' for t in ('similar', 'palettes', 'card_colors', 'card_tags', 'tag_info')))   # up to app build 47
    artwork_tables.write(db, tables)
    one = lambda q: db.execute(q).fetchone()[0]
    every, arts = one('SELECT COUNT(*) FROM cards WHERE image_exact=1'), "(SELECT key FROM arts WHERE {} IS NOT NULL)"
    have = {c: one(f"SELECT COUNT(*) FROM cards WHERE image_exact=1 AND COALESCE(painting_id, 'c:' || id) IN {arts.format(c)}") for c in ('palette', 'near')}
    worst = one('SELECT MIN(precision) FROM art_scenes')
    fixture = one("SELECT value FROM meta WHERE key='fixture'") == '1'
    for section, ok, reason in (
            ('palette_search', have['palette'] == every, 'The colours of each illustration, measured on the picture alone without the frame.'),
            ('visual_similarity', have['near'] >= .99 * every, 'Nearest illustrations by SigLIP 2 embedding and colours, one per drawing, never the same drawing.'),
            ('artwork_explorer', worst >= .8, 'Scenes learned from pictures looked at one by one; each scene keeps only as much of its ranking as was still right on unseen ones.')):
        db.execute('UPDATE gates SET enabled=?, reason=?, evidence=? WHERE section=?', (int(ok and not fixture), reason, json.dumps({'cards_with_a_picture': every, **have, 'least_precise_scene': worst}), section))
        print(f"{section}: {'open' if ok and not fixture else 'closed'}")
    db.commit(); db.execute('VACUUM'); db.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--derived', required=True, type=pathlib.Path)
    ap.add_argument('--pictures', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--into', action='store_true', help='put the tables into the catalog too')
    a = ap.parse_args()
    db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
    arts = Artworks(a.catalog, a.derived)
    cards = collections.OrderedDict()
    columns = ('id', 'language', 'name', 'type', 'image', 'exact', 'painting', 'plain')
    for r in db.execute('''SELECT c.id, c.language, COALESCE(c.english_name, c.name), c.card_type, c.image_id, c.image_exact, c.painting_id, COALESCE(s.type, '')='expansion'
                           FROM cards c LEFT JOIN sets s ON s.id=c.set_id ORDER BY COALESCE(c.released_sort, ''), c.sort, c.id'''):
        c = dict(zip(columns, r))
        cards.setdefault(c['painting'] or c['id'], []).append(c)
    cards = {k: v for k, v in cards.items() if any(c['exact'] for c in v)}
    # The Pokémon on it, in the order the card names them.
    english = dict(db.execute('SELECT dex, name_en FROM species'))
    shown = collections.defaultdict(list)
    for card, dex in db.execute('SELECT card_id, dex FROM card_species'): shown[card].append(dex)
    dex = {k: min(shown[v[0]['id']], key=lambda d: ((v[0]['name'] or '').find(english.get(d, '?')) % 999, d), default=0) for k, v in cards.items()}
    kind = kinds(db, arts, cards)

    who = collections.defaultdict(list)
    for n, k in enumerate(arts.keys):
        if kind[k] != 'energy': who[dex[k] or (cards[k][0]['name'] or '').lower()].append(n)
    files = lambda i: next(p for p in (a.pictures / f'{i}.avif', a.pictures / f'{i}.jpg') if p.exists())
    look = same_drawings(arts, who, files, a.derived / 'same.json')

    pal = {}
    for f in sorted(a.derived.glob('pal-????.npz')):
        z = np.load(f)
        pal.update({str(i): v for i, *v in zip(z['ids'], z['pal'], z['hue'], z['look'])})
    hue, tone = (np.stack([pal[i][j] for i in arts.pictures]).astype(np.float32) for j in (1, 2))
    near = lookalikes(arts, look, kind, [dex[k] for k in arts.keys], hue, tone[:, :2])
    scenes = scene_rows(a.derived, kind)

    boxes = np.load(a.derived / 'windows.npz')
    box = {str(i): b for i, b, clean in zip(boxes['ids'], boxes['box'], boxes['clean']) if clean}
    number = {k: n for n, k in enumerate(cards, 1)}
    rows = {t: [] for t in artwork_tables.TABLES}
    stands = {}
    for k, mine in cards.items():
        for c in mine:
            if c['exact'] and c['image'] in box:
                x, y, w, h = (round(float(v) * 1000) for v in box[c['image']])
                x, y = max(0, x), max(0, y)
                rows['art_crops'].append((c['id'], x, y, min(w, 1000 - x), min(h, 1000 - y)))
        def best(language):
            """The print that shows it best: cut out cleanly and large, from an expansion rather than a promo with a stamp in
            the picture, then the largest, then the first."""
            # A handful of promos exist in other languages only. They stand on the English side, as in the app.
            own = [c for c in mine if c['exact'] and (c['language'] == language or (language == 'en' and c['language'] != 'ja' and all(d['language'] != 'en' for d in mine)))]
            size = {c['id']: float(box[c['image']][2] * box[c['image']][3]) if c['image'] in box else -1 for c in own}
            enough = .85 * max(size.values(), default=0)
            return max(own, key=lambda c: (size[c['id']] >= enough, c['plain'], round(size[c['id']], 2)))['id'] if own else None
        stands[k] = best('en'), best('ja')
        n = arts.at.get(k)
        light, vivid, palette = 60, 30, None
        if n is not None:
            colors, shares, (l, c, _) = pal[arts.pictures[n]]
            light, vivid = round(100 * float(min(max(l, 0), 1))), round(100 * float(min(max(c, 0), 1)))
            palette = ' '.join('%02X%02X%02X:%d' % (*(int(round(float(v))) for v in p[:3]), round(100 * float(p[3]))) for p in colors if p[3] >= .02)
            for c, share in zip(COLORS, shares):
                if share >= CLEAR: rows['art_colors'].append((c, number[k], round(float(share), 3), int(share >= MAIN.get(c, .28))))
        rows['arts'].append((number[k], k if mine[0]['painting'] else 'c:' + k, number[look.get(k, k)], dex[k], light, vivid, len(mine), kind[k], *stands[k], palette,
                             ' '.join(str(number[arts.keys[m]]) for m in near[n]) if n is not None else None))
    rows['art_tags'] = [(s, number[k], round(v, 3), sure) for (s, k), (v, sure) in scenes.items()]

    # A cover for each scene and color: the chosen one, or a strong one that isn't on another cover, in both languages if possible.
    used, cut = set(), {r[0] for r in rows['art_crops']}
    def cover(ranked):
        out = []
        for language in (0, 1):
            fit = [k for k in ranked if stands[k][language] in cut and look.get(k, k) not in used]
            both = [k for k in fit[:40] if all(stands[k])] or fit
            out.append(both[0] if both else None)
        used.update(look.get(k, k) for k in out if k)
        return [stands[k][j] if k else None for j, k in enumerate(out)]
    seen = json.loads(LABELS.read_text())
    for sort, (s, group, label) in enumerate(artwork_tables.SCENES):
        mine = sorted((k for (t, k), (_, sure) in scenes.items() if t == s and sure), key=lambda k: (k != COVERS.get(s), k not in seen[s]['yes'], -scenes[s, k][0]))
        rows['art_scenes'].append((s, group, label, CHECKED.get(s, 1), *cover(mine), sort))
    for j, c in enumerate(COLORS):
        mine = [arts.keys[n] for n in np.argsort(-hue[:, j]) if kind[arts.keys[n]] == 'pokemon' and tone[n, 1] > .1]
        rows['art_color_info'].append((c, *cover(sorted(mine[:300], key=lambda k: k != COVERS.get(c)))))

    a.out.unlink(missing_ok=True)
    out = sqlite3.connect(a.out)
    out.execute('PRAGMA page_size=4096')
    artwork_tables.write(out, rows)
    if bad := artwork_tables.check(out): raise SystemExit('; '.join(bad))
    out.commit(); out.execute('ANALYZE'); out.commit(); out.execute('VACUUM'); out.close()
    drawings = len({r[2] for r in rows['arts']})
    print(f"{len(rows['arts'])} artworks, {drawings} different drawings, {len(rows['art_crops'])} cards with a clean crop, {a.out.stat().st_size / 1e6:.1f} MB")
    for s in SCENES:
        sure = sum(1 for r in rows['art_tags'] if r[0] == s and r[3])
        print(f"  {s:11} {sure:5} sure, {sum(1 for r in rows['art_tags'] if r[0] == s) - sure:5} may fit")
    db.close()
    if a.into: put_into(a.catalog, rows)


if __name__ == '__main__':
    sys.exit(main())
