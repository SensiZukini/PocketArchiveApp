#!/usr/bin/env python3
"""Train the scanner's finish model: is a card plain, a holo, a reverse holo, or one of the ball and symbol patterns?

It learns from the pack's own reference pictures (CardCorpus, CC BY 4.0). Those are flat scans, so every picture is
first given what a phone would see: foil that shines in the right places, uneven light, glare, sleeves, blur, noise.
No photo of a real card is used for training; labelled photos only measure it. Starts from timm's ImageNet weights
(resnet10t.c3_in1k, Apache-2.0). The weights go into the owner's pack and never into the repo.

    python pipeline/train_finish.py --catalog <catalog.sqlite> --images <folder of the catalog's images.file> \\
        --out ../PocketArchiveWork/finish [--steps 1500] [--start round1.pt]
    python pipeline/build_scanner.py ... --finish resnet10t ../PocketArchiveWork/finish/finish.pt

The weights in the pack took five rounds, about 80 minutes on a CPU: 1,500 steps, 1,300 more with --start and --rate
0.0007, 900 more with --rate 0.0005. After each, the mistakes on the test photos showed what the made-up photos lacked:
mirror() came in with the second round, dull_logo() and slow rainbows with the third. Two more rounds of 900 steps, both
from the third with --rate 0.0007 but with --seed 11 and 12, learned the mirror of the newest sets as room() lights it.
What is in the pack is the average of the last three: --blend 0.2 third.pt 0.4 fourth.pt 0.4 fifth.pt. It asks less
often than any of them. A single run is a round of all of it.
Needs numpy, opencv-python-headless, pillow with AVIF, torch and timm.
"""
import argparse, collections, concurrent.futures, os, pathlib, pickle, random, sqlite3, time

import cv2
import numpy as np

from build_scanner import FINISHES, FINISH_SIZE

ARCH, START = 'resnet10t', 'resnet10t.c3_in1k'
KIND = {finish: n for n, group in enumerate(FINISHES) for finish in group}
PLAIN, HOLO, REVERSE = 0, 1, 2
H, W = 360, 256
Y, X = np.mgrid[0:H, 0:W].astype('f4') / np.array([H, W], 'f4')[:, None, None]
NEWEST, STAMPED = {'Mega Evolution', 'MEGA'}, 'EX Ruby & Sapphire'
Picture = collections.namedtuple('Picture', 'card kind foil era pokemon jpeg')


# ---- the pictures ------------------------------------------------------------------------------------------------
def small(path):
    from PIL import Image
    image = np.asarray(Image.open(path).convert('RGB').resize((W, H), Image.LANCZOS))
    return cv2.imencode('.jpg', image[:, :, ::-1], [cv2.IMWRITE_JPEG_QUALITY, 94])[1].tobytes()


def pictures(catalog, folder, cache):
    """One picture per card and finish that shows exactly that finish: all foils, and mostly plain cards that have one."""
    if cache.exists():
        return [Picture(*p) for p in pickle.loads(cache.read_bytes())]
    db = sqlite3.connect(f'file:{catalog}?mode=ro', uri=True)
    files = dict(db.execute('SELECT image_id, file FROM images'))
    about = {c: (era or '', kind == 'pokemon') for c, era, kind in
             db.execute('SELECT c.id, s.era_name, c.card_type FROM cards c JOIN sets s ON s.id = c.set_id')}
    versions = collections.defaultdict(list)
    for card, finish, image, exact in db.execute('SELECT card_id, finish, image_id, image_exact FROM variants ORDER BY card_id, sort'):
        versions[card].append((KIND.get(finish), image if exact and image in files else None))
    db.close()
    chosen, rnd = [], random.Random(1)
    for card, all_ in versions.items():
        shown, foil = {}, any(k is not None and k >= REVERSE for k, _ in all_)
        for kind, image in all_:
            if kind is not None and image:
                shown.setdefault(kind, image)
        if any(k >= REVERSE for k in shown) or (foil and rnd.random() < 0.75) or rnd.random() < 0.05:
            chosen += [(card, kind, foil, image) for kind, image in shown.items()]
    with concurrent.futures.ProcessPoolExecutor() as pool:
        jpegs = pool.map(small, [folder / files[c[3]] for c in chosen], chunksize=64)
        out = [Picture(card, kind, foil, *about[card], jpeg) for (card, kind, foil, _), jpeg in zip(chosen, jpegs)]
    cache.write_bytes(pickle.dumps([tuple(p) for p in out]))
    return out


# ---- foil and light ----------------------------------------------------------------------------------------------
def field(r, strength, grid=(4, 3)):
    """Something that changes slowly over the card."""
    return cv2.resize(r.normal(0, 1, grid).astype('f4'), (W, H), interpolation=cv2.INTER_CUBIC) * strength


def grey(x):
    return (x @ np.array([0.3, 0.59, 0.11], 'f4'))[:, :, None]


def around_artwork(p, soft=3):
    """1 everywhere but in the artwork's window, which sits a little differently by era."""
    x0, x1, y0, y1 = 0.075, 0.925, 0.10, 0.475
    if p.era.startswith(('Original', 'Neo', 'Legendary', 'e-Card', 'VS', 'Web')):
        x0, x1, y0, y1 = 0.11, 0.89, 0.12, 0.52
    elif p.era in (STAMPED, 'PCG Era', 'Advanced Generation'):
        x0, x1, y0, y1 = 0.09, 0.91, 0.11, 0.49
    m = np.ones((H, W), 'f4')
    m[int(y0 * H):int(y1 * H), int(x0 * W):int(x1 * W)] = 0
    return cv2.GaussianBlur(m, (0, 0), soft)


def shine(r, image, where, strong=1.0, slow=0.25):
    """Foil: brighter and darker patches, rainbow colours, streaks."""
    f = field(r, r.uniform(0.05, 0.55) * strong) + r.normal(0, 0.3) * (X - 0.5) * 2 + r.normal(0, 0.35) * (Y - 0.5) * 2 + r.normal(0, 0.15)
    out = image * np.exp(f)[:, :, None]
    if r.random() < 0.55:   # in bands, or one slow rainbow over all of it
        t, s, bands = r.uniform(0, 2 * np.pi), r.uniform(0.05, 0.4), r.uniform(1, 9)
        if r.random() < slow: s, bands = r.uniform(0.12, 0.5), r.uniform(1, 4)
        phase = (X * np.cos(t) + Y * 1.4 * np.sin(t)) * bands + field(r, r.uniform(0, 0.6)) + r.uniform(0, 6)
        out = out * np.stack([1 + s * np.sin(phase + o) for o in (0, 2.1, 4.2)], 2)
    if r.random() < 0.35:
        t = r.choice([0, r.uniform(0, np.pi)])
        q = X * np.cos(t) + Y * 1.4 * np.sin(t)
        for _ in range(r.integers(1, 4)):
            out = out + r.uniform(0.05, 0.45) * np.exp(-((q - r.uniform(-0.2, 1.4)) / r.uniform(0.015, 0.09)) ** 2)[:, :, None] * r.uniform(0.6, 1, 3)
    return image + (out - image) * where[:, :, None]


def room(r):
    """What a mirror shows, in stops of light: slow changes, a few edges, now and then the dark phone above the card."""
    f = field(r, r.uniform(0.05, 0.35), (4, 2)) + r.normal(0, 0.4) * (Y - 0.5) * 2 + r.normal(0, 0.3) * (X - 0.5) * 2
    for _ in range(r.integers(0, 4)):
        t = r.uniform(0, 2 * np.pi)
        f = f + r.normal(0, 0.3) * np.tanh((X * np.cos(t) + Y * 1.4 * np.sin(t) - r.uniform(-1, 1.4)) / r.uniform(0.02, 0.25))
    if r.random() < 0.3:
        x, y, s = r.uniform(0.1, 0.9), r.uniform(0.4, 1), r.uniform(0.02, 0.1)
        inside = lambda d, half: 1 / (1 + np.exp(np.clip((np.abs(d) - half) / s, -30, 30)))
        f = f - r.uniform(0.2, 1) * inside(X - x, r.uniform(0.15, 0.4)) * inside(Y - y, r.uniform(0.1, 0.4))
    return f.astype('f4')


def mirror(r, image, where, p):
    """The newest sets' reverse holo: ink on a plain, brushed mirror, as bright or dark as what it reflects. Symbols and
    letters printed over white, and mostly the bar with the name, stay as they are."""
    m = where.copy()
    if r.random() < 0.75:   # not on the border
        b = r.uniform(0.03, 0.05)
        m[:int(b * H)] = m[H - int(b * H):] = 0
        m[:, :int(b * W)] = m[:, W - int(b * W):] = 0
    if r.random() < (0.3 if p.pokemon else 0.7):
        m[:int(0.11 * H)] *= r.uniform(0, 0.6)
    if not p.pokemon and r.random() < 0.6:   # nor in the rule box of a Trainer
        m[int(0.865 * H):int(0.955 * H), int(0.33 * W):int(0.97 * W)] *= r.uniform(0, 0.4)
    if r.random() < 0.8:
        light = image.min(2)
        around = cv2.morphologyEx(light, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15)))
        m *= 1 - r.uniform(0.4, 1) * np.clip((light - around - 0.12) / 0.2, 0, 1) * np.clip((0.6 - around) / 0.1, 0, 1)
    level, f = r.uniform(0.2, 0.7) if r.random() < 0.55 else r.uniform(0.6, 1.15), room(r)
    body = f[where > 0.9]
    if level > 0.6: f = (f - body.mean()) * max(1, r.uniform(0.14, 0.3) / (body.std() + 1e-4)) + body.mean()   # it is never as even as paper
    f = np.log(level) + f - 0.5 * body.mean()
    if r.random() < 0.8:   # its grain, or brushed lines
        long = r.uniform(3, 12) if r.random() < 0.4 else r.uniform(0.6, 1)
        g = cv2.GaussianBlur(r.normal(0, 1, (H, W)).astype('f4'), (0, 0), sigmaX=long, sigmaY=0.6)
        f = f + g / g.std() * r.uniform(0.01, 0.06)
    light = np.exp(f)[:, :, None] * (1 + r.normal(0, 0.05, 3) + r.normal(0, 0.05, 3) * field(r, 1.0, (3, 2))[:, :, None]).astype('f4')
    image = image + (np.minimum(image * light, 1.15) - image) * m[:, :, None]
    return shine(r, image, m, 0.6) if r.random() < 0.15 else image


def dull_logo(r, image, base, where):
    """The set's logo on the picture of a reverse holo is bright in a scan; on a real card it is a metal that shines or doesn't."""
    d = cv2.GaussianBlur(np.abs(image - base).mean(2), (0, 0), 1.2) * (1 - where)
    d[:int(0.3 * H)] = 0
    m = (np.clip((d - 0.06) / 0.1, 0, 1) * r.uniform(0.5, 1))[:, :, None]
    metal = grey(image) * r.uniform(0.5, 1.2) * np.array([r.uniform(0.75, 1.15), r.uniform(0.75, 1.05), r.uniform(0.6, 1.15)], 'f4') + r.uniform(0, 0.25)
    return image + (metal - image) * m


def photograph(r, image):
    """What a phone makes of it: 320 x 224, 8 bits."""
    if r.random() < 0.6: image = image * np.exp(field(r, r.uniform(0.02, 0.22), (3, 2)))[:, :, None]
    if r.random() < 0.3: image = image * np.exp(r.normal(0, 0.35) * (Y - 0.5) * 2 + r.normal(0, 0.2) * (X - 0.5) * 2)[:, :, None]
    if r.random() < 0.2: image = image * np.exp(room(r) * r.uniform(0.2, 0.7))[:, :, None]   # shadows
    if r.random() < 0.25:   # a lamp's glare
        image = image + r.uniform(0.1, 0.7) * np.exp(-(((X - r.random()) / r.uniform(0.05, 0.3)) ** 2 + ((Y - r.random()) / r.uniform(0.05, 0.3)) ** 2))[:, :, None]
    g = grey(image)
    image = np.clip(g + (image - g) * r.uniform(0.6, 1.2), 0, 1) ** r.uniform(0.75, 1.35)
    image = image * np.array([1, r.uniform(0.84, 1.03), r.uniform(0.5, 1.08)], 'f4') * r.uniform(0.4, 1.15)
    if r.random() < 0.35:   # a sleeve's haze
        haze = r.uniform(0.03, 0.25)
        image = image * (1 - haze) + haze * r.uniform(0.3, 0.8)
    image = np.clip(image, 0, 1.05)
    corners = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], 'f4') * [W, H]
    moved = corners + r.normal(0, 0.012, (4, 2)) * [W, H]
    image = cv2.warpPerspective(image, cv2.getPerspectiveTransform(np.float32(corners), np.float32(moved)), (W, H),
                                borderValue=[float(v) for v in r.uniform(0, 0.8, 3)])
    if r.random() < 0.75:   # a small card in a large picture
        w = int(r.uniform(100, 240))
        image = cv2.resize(cv2.resize(image, (w, int(w * 1.4)), interpolation=cv2.INTER_AREA), (W, H))
    if r.random() < 0.2:   # a moving hand
        s = int(r.integers(2, 6))
        k = np.eye(s, dtype='f4') / s if r.random() < 0.5 else np.pad(np.full((1, s), 1 / s, 'f4'), ((s // 2, s - s // 2 - 1), (0, 0)))
        image = cv2.filter2D(image, -1, k)
    image = cv2.resize(image, FINISH_SIZE[::-1], interpolation=cv2.INTER_AREA)
    image = (np.clip(image + r.normal(0, r.uniform(0, 0.03), image.shape), 0, 1) * 255).astype('u1')
    if r.random() < 0.6: image = cv2.imdecode(cv2.imencode('.jpg', image, [cv2.IMWRITE_JPEG_QUALITY, int(r.uniform(35, 92))])[1], 1)
    return image


class Examples:
    """Endless made-up photos. Reverse holos are also made from plain cards, where a set has few pictures of them."""

    def __init__(self, all_, count, seed):
        self.all, self.count, self.seed = all_, count, seed
        self.by = [[p for p in all_ if p.kind == k] for k in range(len(FINISHES))]
        self.pair = {(p.card, p.kind): p for p in all_}
        plain, home = [p for p in self.by[PLAIN] if p.foil], lambda p: p.card.rsplit('/', 1)[0]
        have = collections.Counter(map(home, self.by[REVERSE]))
        self.plain = plain
        self.newest = [p for p in plain if p.era in NEWEST and 'basic-energy' not in p.card] or plain
        self.trainers = [p for p in self.newest if not p.pokemon]
        self.lacking = [p for p in plain if p.era not in NEWEST and have[home(p)] < 12] or plain
        self.new_reverse = [p for p in self.by[REVERSE] if p.era in NEWEST]
        self.new_holos = [p for p in self.by[HOLO] if p.era in NEWEST and 'japanese' not in p.card]
        self.stamped = [p for p in self.by[REVERSE] if p.era == STAMPED]
        # Pairs of one card, plain and reverse, whose difference can be laid over another card. Ascended Heroes has patterns of its own.
        self.donors = [(self.base(p), p) for p in self.new_reverse if self.base(p) and 'ascended' not in p.card]

    def base(self, p):
        return self.pair.get((p.card, PLAIN)) or self.pair.get((p.card, HOLO))

    def load(self, p):
        return cv2.imdecode(np.frombuffer(p.jpeg, 'u1'), 1)[:, :, ::-1].astype('f4') / 255

    def __len__(self):
        return self.count

    def __getitem__(self, i):
        rnd = random.Random(self.seed * 1000003 + i)
        new = lambda: rnd.choice(self.trainers if self.trainers and rnd.random() < 0.45 else self.newest)
        u, made = rnd.random(), None
        if u < 0.34:
            v = rnd.random()
            kind, p = PLAIN, rnd.choice(self.plain if v < 0.46 else self.by[PLAIN]) if v < 0.54 else new() if v < 0.90 else rnd.choice(self.lacking)
        elif u < 0.47: kind, p = HOLO, rnd.choice(self.new_holos if self.new_holos and rnd.random() < 0.3 else self.by[HOLO])
        elif u < 0.67:
            v = rnd.random()
            kind, p = REVERSE, rnd.choice(self.new_reverse if v < 0.06 else self.stamped if v < 0.28 else self.by[REVERSE])
        elif u < 0.82: kind, p, made = REVERSE, rnd.choice(self.new_holos) if self.new_holos and rnd.random() < 0.12 else new(), 'new'
        elif u < 0.90: kind, p, made = REVERSE, rnd.choice(self.lacking), 'old'
        else:
            kind = 3 if u < 0.93 else 4 if u < 0.965 else 5
            p = rnd.choice(self.by[kind])
        return self.make(np.random.default_rng(rnd.getrandbits(40)), p, kind, made), kind

    def make(self, r, p, kind, made):
        image, where = self.load(p), around_artwork(p)
        if made == 'new' and (r.random() < 0.8 or not self.donors):
            image = mirror(r, image, where, p)
        elif made == 'new':
            like = [d for d in self.donors if d[1].pokemon == p.pokemon] or self.donors
            before, after = like[r.integers(len(like))]
            change = np.log(cv2.GaussianBlur(self.load(after), (0, 0), 6) + 0.03) - np.log(cv2.GaussianBlur(self.load(before), (0, 0), 6) + 0.03)
            image = shine(r, image * np.exp(np.clip(change, -1.6, 0.8) * r.uniform(0.4, 1.15) * where[:, :, None]), where)
        elif made == 'old':
            g, u = grey(image), r.uniform(0, 0.5)
            image = shine(r, image + (image * (1 - u) + g * u * r.uniform(0.7, 1.1) - image) * where[:, :, None], where, 1.4, slow=0.6)
        elif kind == REVERSE and p.era == STAMPED and self.base(p) and r.random() < 0.6:
            image = dull_logo(r, image, self.load(self.base(p)), where)
            image = shine(r, image, where, slow=0.6) if r.random() < 0.6 else image
        elif kind >= REVERSE and r.random() < (0.45 if p.era == STAMPED else 0.8):   # the EX sets print their logo on it: that shows without any shine
            base = self.base(p)
            if base and r.random() < 0.7:   # where the two pictures of the card differ is where the foil is
                d = cv2.GaussianBlur(np.abs(np.log(image + 0.05) - np.log(self.load(base) + 0.05)).mean(2), (0, 0), 5)
                m = np.clip((d - 0.08) / 0.2, 0, 1)
                where = m if m.mean() >= 0.2 else where
            image = shine(r, image, where)
        elif kind == HOLO and r.random() < 0.85:
            image = shine(r, image, 1 - where)
        return photograph(r, image)


# ---- training ----------------------------------------------------------------------------------------------------
def main():
    import timm, torch
    ap = argparse.ArgumentParser()
    ap.add_argument('--catalog', type=pathlib.Path)
    ap.add_argument('--images', type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--steps', type=int, default=1500)
    ap.add_argument('--rate', type=float, default=0.0015)
    ap.add_argument('--start', type=pathlib.Path, help='weights of an earlier round')
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--blend', nargs='+', metavar='SHARE WEIGHTS', help='no training: the average of earlier rounds that began alike')
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    if a.blend:
        rounds = [(float(share), torch.load(f, map_location='cpu', weights_only=True)) for share, f in zip(a.blend[::2], a.blend[1::2], strict=True)]
        if abs(sum(share for share, _ in rounds) - 1) > 0.01:
            raise SystemExit('--blend: the shares must add up to 1')
        last = rounds[-1][1]
        torch.save({k: sum(share * w[k] for share, w in rounds) if v.is_floating_point() else v for k, v in last.items()}, a.out / 'finish.pt')
        return
    if not (a.catalog and a.images):
        ap.error('--catalog and --images are needed to train')
    cv2.setNumThreads(1)
    torch.manual_seed(a.seed)
    batch, workers = 48, max(1, (os.cpu_count() or 2) - 1)
    examples = Examples(pictures(a.catalog, a.images, a.out / 'pictures.pickle'), a.steps * batch, a.seed)
    print('pictures by finish', [len(k) for k in examples.by], flush=True)
    net = timm.create_model(ARCH if a.start else START, pretrained=not a.start, num_classes=len(FINISHES))
    if a.start: net.load_state_dict(torch.load(a.start, map_location='cpu', weights_only=True))
    net.drop_rate = 0.2
    net = net.to(memory_format=torch.channels_last).train()
    torch.set_num_threads(max(1, (os.cpu_count() or 2) // 2))
    mean, std = (torch.tensor(v).view(1, 3, 1, 1) for v in ([0.485, 0.456, 0.406], [0.229, 0.224, 0.225]))
    opt = torch.optim.AdamW(net.parameters(), a.rate, weight_decay=0.03)
    plan = torch.optim.lr_scheduler.OneCycleLR(opt, a.rate, a.steps, pct_start=0.12)
    loader, started, mark = torch.utils.data.DataLoader(examples, batch, num_workers=workers, prefetch_factor=4), time.time(), None
    for step, (x, y) in enumerate(loader, 1):
        x = ((x.permute(0, 3, 1, 2).float() / 255 - mean) / std).contiguous(memory_format=torch.channels_last)
        with torch.autocast('cpu', torch.bfloat16):
            loss = torch.nn.functional.cross_entropy(net(x), y, label_smoothing=0.03)
        opt.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(net.parameters(), 2.0)
        opt.step()
        plan.step()
        mark = loss.item() if mark is None else 0.95 * mark + 0.05 * loss.item()
        if step % 100 == 0 or step == a.steps:
            torch.save(net.state_dict(), a.out / 'finish.pt')
            print(f'step {step} of {a.steps}, loss {mark:.3f}, {time.time() - started:.0f} s', flush=True)


if __name__ == '__main__':
    main()
