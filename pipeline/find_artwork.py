#!/usr/bin/env python3
"""Where the illustration sits on every card, so that colours, scenes and the picture-only views never see the frame.

A card's frame is the same on every card of its kind in a set, and its illustration is not. So for each kind the edges
that most of its cards share are the frame, the inset and the printed lines, and the widest rectangle between them is the
illustration. A small text finder then looks at each crop itself: printed words (a stamp, a name across a full-art card)
cut the rectangle down, and a card left with too little of its picture is marked as having no clean crop. Strips of frame
or empty paper that are still there along a side are cut off last.

Writes <out>/windows.npz: ids (picture ids), box (N x 4: x, y, w, h as fractions of the card), clean (N, 0 or 1).

    pip install onnxruntime opencv-python-headless pillow numpy
    python pipeline/find_artwork.py --pictures <folder of <picture id>.avif or .jpg> --catalog catalog.sqlite --detector ch_PP-OCRv4_det_infer.onnx --out derived
Text finder: PP-OCRv4 detection, SWHL/RapidOCR on Hugging Face (Apache-2.0).
"""
import argparse, collections, json, pathlib, random, sqlite3, sys
from multiprocessing import Pool
import cv2
import numpy as np

W, H = 240, 336            # the size the layouts are compared at
AREA = (.05, .07, .95, .72)  # an illustration never reaches beyond this part of the card, and always holds CENTER
CENTER = (.5, .33)
SMALLEST = .17             # of the card's area: less than this is no picture of the picture
LINE = 70                  # Sobel strength that counts as an edge
WHOLE = (.07, .10, .93, .56)  # where to look on a card drawn over its whole face


def read(path):
    if path.suffix == '.jpg':
        return cv2.imread(str(path))
    from PIL import Image
    return np.asarray(Image.open(path).convert('RGB'))[:, :, ::-1]


def edges(img):
    g = cv2.GaussianBlur(cv2.cvtColor(cv2.resize(img, (W, H), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2GRAY), (3, 3), 0).astype(np.float32)
    return np.abs(cv2.Sobel(g, cv2.CV_32F, 1, 0, ksize=3)), np.abs(cv2.Sobel(g, cv2.CV_32F, 0, 1, ksize=3))


def widest(blocked):
    """The largest rectangle around CENTER, inside AREA, without a blocked pixel: x0, y0, x1, y1 in pixels."""
    b = blocked.copy()
    x0, y0, x1, y1 = (round(v * s) for v, s in zip(AREA, (W, H, W, H)))
    b[:y0] = b[y1:] = True; b[:, :x0] = b[:, x1:] = True
    cx, cy = round(CENTER[0] * W), round(CENTER[1] * H)
    best, box = 0, None
    # For every pair of top and bottom row, the free columns around the middle. Tops and bottoms lie on either side of CENTER.
    up = np.maximum.accumulate(b[:cy + 1][::-1], 0)[::-1]     # blocked anywhere between this row and the middle one
    down = np.maximum.accumulate(b[cy:], 0)
    for t in range(cy, y0 - 1, -1):
        if up[t, cx]: break
        rows = up[t] | down                                 # one row per bottom
        left = W - 1 - np.argmax(rows[:, :cx + 1][:, ::-1], 1) - (W - 1 - cx)    # nearest blocked column to the left
        left = np.where(rows[:, :cx + 1].any(1), left, -1)
        right = np.where(rows[:, cx:].any(1), np.argmax(rows[:, cx:], 1) + cx, W)
        area = np.maximum(right - left - 1, 0) * (np.arange(len(rows)) + cy - t + 1) * ~rows[:, cx]
        # Pictures are composed around their middle: rather lose a strip at the top than one side.
        area = area * (1 - 3 * np.maximum(np.abs((left + right) / 2 / W - .5) - .02, 0))
        k = int(area.argmax())
        if area[k] > best:
            best, box = area[k], (int(left[k]) + 1, t, int(right[k]), cy + k + 1)
    return box


def layout(paths):
    """The illustration's rectangle on cards of one kind, from what their pictures have in common."""
    hits = np.zeros((H, W), np.float32)
    for p in paths:
        gx, gy = edges(read(p))
        hits += cv2.dilate((np.maximum(gx, gy) > LINE).astype(np.uint8), np.ones((3, 3), np.uint8))
    common = (hits / len(paths) > (.8 if len(paths) >= 12 else .88)).astype(np.uint8)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(common, connectivity=8)
    specks = [k for k in range(1, n) if stats[k, cv2.CC_STAT_AREA] < 60 and max(stats[k, 2:4]) < 14]
    common[np.isin(lab, specks)] = 0
    box = widest(common.astype(bool))
    if not box: return None
    x0, y0, x1, y1 = box
    return ((x0 + 1.5) / W, (y0 + 1.5) / H, (x1 - 1.5) / W, (y1 - 1.5) / H)


def line(share, a, b, inner):
    """The row (or column) between `a` and `b` that a line runs along on most cards; of several, the one nearest the picture."""
    s = np.maximum.reduce([share, np.roll(share, 1), np.roll(share, -1)])[a:b]      # one pixel up or down is the same line
    if s.max() < .4: return None
    good = np.flatnonzero(s >= .8 * s.max()) + a
    return int(good.max() if inner > 0 else good.min())


def drawn(paths):
    """The illustration's rectangle from the long straight lines that cards of one kind share. For kinds whose pictures have
    more in common than the frame, like the person in the middle of every Supporter, so that `layout` finds no room."""
    lines = [(gx > LINE, gy > LINE) for gx, gy in (edges(read(p)) for p in paths)]
    thick = lambda m, kernel: cv2.dilate(m.astype(np.uint8), np.ones(kernel, np.uint8))
    across = np.mean([thick(gy, (3, 1))[:, round(.14 * W):round(.86 * W)].mean(1) > .65 for _, gy in lines], 0)
    t, b = line(across, round(.08 * H), round(.32 * H), 1), line(across, round(.38 * H), round(.62 * H), -1)
    if t is None or b is None: return None
    down = np.mean([thick(gx, (1, 3))[t + 4:b - 4].mean(0) > .65 for gx, _ in lines], 0)
    l, r = line(down, round(.02 * W), round(.17 * W), 1), line(down, round(.83 * W), round(.98 * W), -1)
    if l is None or r is None: return None
    return ((l + 2.5) / W, (t + 2.5) / H, (r - 1.5) / W, (b - 1.5) / H)


def framed(img, box):
    """How much of the rectangle's outline has a line running along it on this very card, 0...1."""
    gx, gy = edges(img)
    x0, y0, x1, y1 = (int(round(v * s)) for v, s in zip(box, (W, H, W, H)))
    side = lambda a, axis: float((a.max(axis) > LINE).mean()) if a.size else 0
    return (side(gy[max(0, y0 - 6):y0 + 3, x0:x1], 0) + side(gy[y1 - 3:y1 + 6, x0:x1], 0)
            + side(gx[y0:y1, max(0, x0 - 6):x0 + 3], 1) + side(gx[y0:y1, x1 - 3:x1 + 6], 1)) / 4


class Words:
    """Printed words in a picture, as boxes (x0, y0, x1, y1) in fractions of it."""
    def __init__(self, model):
        import onnxruntime as ort
        so = ort.SessionOptions(); so.intra_op_num_threads = 1
        self.net = ort.InferenceSession(str(model), so, providers=['CPUExecutionProvider'])
        self.name = self.net.get_inputs()[0].name

    def __call__(self, img, width=416):
        h = max(64, round(img.shape[0] / img.shape[1] * width / 32) * 32)
        x = (cv2.resize(img, (width, h)).astype(np.float32) / 255 - (.485, .456, .406)) / (.229, .224, .225)
        p = self.net.run(None, {self.name: x.transpose(2, 0, 1)[None].astype(np.float32)})[0][0, 0]
        out = []
        for c in cv2.findContours((p > .3).astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)[0]:
            bx, by, bw, bh = cv2.boundingRect(c)
            if bw * bh < 40 or p[by:by + bh, bx:bx + bw][p[by:by + bh, bx:bx + bw] > .3].mean() < .62: continue
            g = .55 * min(bw, bh)     # the net marks the core of a line; the letters reach further
            out.append(((bx - g) / width, (by - g) / h, (bx + bw + g) / width, (by + bh + g) / h))
        return out


def both(a, b):
    """The words that two looks at a picture agree on. Drawn lines can pass for letters at one size, rarely at two."""
    share = lambda p, q: max(0, min(p[2], q[2]) - max(p[0], q[0])) * max(0, min(p[3], q[3]) - max(p[1], q[1]))
    size = lambda p: (p[2] - p[0]) * (p[3] - p[1])
    return [p for p in a if any(share(p, q) > .4 * min(size(p), size(q)) for q in b)]


def without(box, words):
    """The largest part of a rectangle that no word touches."""
    if not words: return box
    x0, y0, x1, y1 = box
    xs0 = [x0] + [w[2] for w in words if x0 < w[2] < x1]; xs1 = [x1] + [w[0] for w in words if x0 < w[0] < x1]
    ys0 = [y0] + [w[3] for w in words if y0 < w[3] < y1]; ys1 = [y1] + [w[1] for w in words if y0 < w[1] < y1]
    best, out = 0, None
    for a in xs0:
        for c in xs1:
            if c <= a: continue
            for b in ys0:
                for d in ys1:
                    s = (c - a) * (d - b)
                    if d <= b or s <= best or not .7 < (c - a) * 63 / ((d - b) * 88) < 2.6: continue
                    if all(w[2] <= a or w[0] >= c or w[3] <= b or w[1] >= d for w in words): best, out = s, (a, b, c, d)
    return out


def strips(crop):
    """How much of each side (left, top, right, bottom) is still frame, 0...1: even along the side, and ending in one straight
    line. The empty paper of a Trainer card can follow below a picture, so there the look goes further in, if it is very even."""
    k = 360 / max(crop.shape[:2])
    img = cv2.GaussianBlur(cv2.resize(crop, None, fx=k, fy=k, interpolation=cv2.INTER_AREA), (3, 3), 0).astype(np.float32)
    out = []
    for side in range(4):
        a = img if side % 2 else img.transpose(1, 0, 2)          # rows that run along the side, counted from it inwards
        if side > 1: a = a[::-1]
        size, near, m = len(a), int(len(a) * .16), int(a.shape[1] * .04)
        far = max(3, int(size * .36) if side == 3 else near)
        a = a[:far + 3, m:a.shape[1] - m]
        line = cv2.dilate((np.abs(a[2:] - a[:-2]).max(2) > 26).astype(np.uint8), np.ones((3, 1), np.uint8)).mean(1)    # how much of the side changes at once
        rough = np.cumsum([np.percentile(row, 85) for row in np.abs(a[:, 3:] - a[:, :-3]).max(2)])
        cuts = [r + 2 for r in range(1, far) if line[r] >= .72 and rough[r - 1] / r < (9 if r <= near else 4.5)]
        out.append(max(cuts, default=0) / size)
    return out


def trimmed(img, box):
    """A rectangle without the strips along its sides."""
    h, w = img.shape[:2]
    x0, y0, x1, y1 = box
    l, t, r, b = strips(img[int(y0 * h):int(y1 * h), int(x0 * w):int(x1 * w)])
    return x0 + l * (x1 - x0), y0 + t * (y1 - y0), x1 - r * (x1 - x0), y1 - b * (y1 - y0)


def partial(name, typ, stage):
    """A symbol, a part of a picture, or a picture on its side: never shown as an illustration of its own."""
    return typ == 'energy' or any(what == stage or name.endswith(what) for what in ('LEGEND', 'V-UNION', 'BREAK'))


def kinds(db):
    """Cards that share a layout, from the closest sense of 'the same kind' to the widest."""
    sets = {i: (e, l) for i, e, l in db.execute('SELECT id, era_id, language FROM sets')}
    rows = db.execute("""SELECT c.id, c.name, c.set_id, c.card_type, c.rarity, c.image_id, COALESCE(c.painting_id, c.id), t.body
                         FROM cards c LEFT JOIN card_text t ON t.card_id=c.id WHERE c.image_exact=1 ORDER BY c.id""")
    for cid, name, s, typ, rarity, image, art, body in rows:
        b = json.loads(body) if body else {}
        what = (typ, b.get('subtype') if typ != 'pokemon' else b.get('stage'), bool(b.get('evolvesFrom')))
        yield cid, image, art, partial(name, typ, b.get('stage')), [(s, rarity, *what), (*sets[s], rarity, *what), (*sets[s], *what), (sets[s][1], rarity, *what)]


def start(folder, model):
    global FOLDER, FIND
    cv2.setNumThreads(1)
    FOLDER, FIND = folder, Words(model)


def picture(i):
    p = FOLDER / f'{i}.jpg'
    return p if p.exists() else FOLDER / f'{i}.avif'


def one_layout(job):
    key, ids = job
    return key, layout([picture(i) for i in ids]), len(ids)


def one_drawing(job):
    key, ids = job
    return key, drawn([picture(i) for i in ids]), len(ids)


def one_card(job):
    image, options = job
    img = read(picture(image)); h, w = img.shape[:2]
    # The layout whose outline this card really has; a card drawn over its whole face has none, and keeps its own kind's.
    size = [(o[2] - o[0]) * (o[3] - o[1]) for o in options]
    scores = [framed(img, o) for o in options]
    k = int(np.argmax([f + .4 * s / max(size) + (.1 if i == 0 else 0) for i, (f, s) in enumerate(zip(scores, size))]))
    x0, y0, x1, y1 = box = options[k]
    crop = img[int(y0 * h):int(y1 * h), int(x0 * w):int(x1 * w)]
    words = FIND(crop)
    if words: words = both(words, FIND(crop, 608))
    words = [(x0 + a * (x1 - x0), y0 + b * (y1 - y0), x0 + c * (x1 - x0), y0 + d * (y1 - y0)) for a, b, c, d in words]
    left = without(box, words)
    clean = bool(left) and (left[2] - left[0]) * (left[3] - left[1]) >= SMALLEST
    out = trimmed(img, left if clean else box)     # without a clean crop, the whole window: words and all, it still has the picture's colours
    return image, (out[0], out[1], out[2] - out[0], out[3] - out[1]), float(clean), scores[k], len(words)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--pictures', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--detector', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--only', help='a set id, to try it out')
    a = ap.parse_args()
    db = sqlite3.connect(a.catalog)
    cards = list(kinds(db))
    groups = collections.defaultdict(dict)
    for cid, image, art, part, keys in cards:
        for k in keys: groups[k].setdefault(art, image)       # one picture per painting: reprints would look like a shared frame
    wanted = {k for c in cards if not a.only or c[0].startswith(a.only) for k in c[4]}
    rng = random.Random(1)
    jobs = [(k, rng.sample(sorted(v.values()), min(len(v), 36))) for k, v in sorted(groups.items(), key=str) if len(v) >= 10 and k in wanted]
    with Pool(4, start, (a.pictures, a.detector)) as pool:
        boxes = {}
        for key, box, n in pool.imap_unordered(one_layout, jobs, chunksize=4):
            if box and (box[2] - box[0]) * (box[3] - box[1]) >= SMALLEST: boxes[key] = box
        print(f'{len(boxes)} layouts from {len(jobs)} kinds of card', flush=True)
        # Some kinds show no layout. There the frame's own lines are looked for, and where even those are missing, cards choose
        # among all layouts of their era.
        lost = {k for *_, keys in cards if not any(k in boxes for k in keys) for k in keys}
        lines = {key: box for key, box, n in pool.imap_unordered(one_drawing, [j for j in jobs if j[0] in lost], chunksize=4)
                 if box and (box[2] - box[0]) * (box[3] - box[1]) >= SMALLEST}
        print(f'{len(lines)} frames for {len(lost)} kinds without a layout', flush=True)
        era = collections.defaultdict(dict)
        for *_, keys in cards:
            for k in keys:
                if k in boxes: era[keys[2][:2]][tuple(round(v, 2) for v in boxes[k])] = tuple(round(v, 4) for v in boxes[k])
        todo, parts = {}, set()
        for cid, image, art, part, keys in cards:
            if a.only and not cid.startswith(a.only): continue
            known = boxes if any(k in boxes for k in keys) else lines
            options = list(dict.fromkeys(tuple(round(v, 4) for v in known[k]) for k in keys if k in known))
            todo.setdefault(image, options or [*sorted(era[keys[2][:2]].values()), WHOLE])
            if part: parts.add(image)
        out = []
        for n, r in enumerate(pool.imap_unordered(one_card, todo.items(), chunksize=16)):
            out.append(r)
            if n % 8000 == 0: print(n, len(todo), flush=True)
    out.sort()
    a.out.mkdir(parents=True, exist_ok=True)
    clean = np.array([r[2] and r[0] not in parts for r in out], np.uint8)
    np.savez(a.out / 'windows.npz', ids=np.array([r[0] for r in out]), box=np.array([r[1] for r in out], np.float32), clean=clean,
             framed=np.array([r[3] for r in out], np.float32), words=np.array([r[4] for r in out], np.int16))
    print(f'{len(out)} pictures, {int(clean.sum())} with a clean crop')


if __name__ == '__main__':
    sys.exit(main())
