#!/usr/bin/env python3
"""What the illustrations show: the scenes people can browse by, and how each one is recognised.

An image model alone isn't good enough: asked for "a cave" it brings anything dark. So pictures were looked at, scene by
scene. scene_labels.json says of which artworks a scene is clearly true (yes), arguable (maybe) or not true (no). One small
classifier per scene learns from that, on top of compute_artwork.py's embeddings. Afterwards pictures nobody had looked at,
spread over its ranking, showed how far down that ranking can be trusted: SCENES says how far ("sure") and how far it is
still worth a look ("may").

    python pipeline/scenes.py learn --catalog catalog.sqlite --out derived              -> derived/scenes.npz
    python pipeline/scenes.py sheet --catalog catalog.sqlite --out derived --pictures <folder> --scene cave [--spread]
                                                        a numbered sheet of artworks nobody has looked at -> derived/sheets
    python pipeline/scenes.py note  --out derived --scene cave --yes 1,4,7 --maybe 2,9   what the sheet shows; the rest is "no"
    python pipeline/scenes.py words --model text_model.onnx --tokenizer tokenizer.json   -> scene_words.npz, only when a phrase changes

Sheets show real cards: they stay out of the repository. The labels are artwork ids and nothing else.
"""
import argparse, json, pathlib, sys, zlib
import numpy as np
from compute_artwork import illustration, paintings

HERE = pathlib.Path(__file__).parent
LABELS, WORDS = HERE / 'scene_labels.json', HERE / 'scene_words.npz'
# id: how far down the ranking is right, how far it may fit, phrases for the image model. Names: artwork_tables.SCENES.
SCENES = {
    'forest': (201, 814, ['a scene in a forest with trees', 'deep woods, jungle', 'among the trees of a forest']),
    'meadow': (235, 524, ['a scene in a green meadow', 'an open field of grass', 'a grassy plain under the sky']),
    'flowers': (334, 813, ['a field of flowers', 'surrounded by colorful flowers', 'flowers in bloom']),
    'garden': (0, 48, ['a farm with crops', 'a vegetable garden', 'an orchard with fruit and berries']),
    'river': (0, 193, ['a river flowing', 'a calm lake or pond', 'a waterfall']),
    'sea': (0, 101, ['the open sea with waves', 'surfing on ocean waves', 'the surface of the ocean']),
    'beach': (0, 116, ['a scene on a sandy beach', 'the seashore', 'a tropical beach with palm trees']),
    'underwater': (250, 413, ['an underwater scene', 'deep under the sea with bubbles', 'a coral reef under water']),
    'mountains': (0, 216, ['a mountain landscape', 'mountain peaks in the background', 'standing on a mountain top']),
    'cave': (0, 105, ['inside a dark cave', 'a cavern with glowing crystals', 'rock walls of a cave']),
    'volcano': (0, 88, ['a volcano erupting', 'flowing lava', 'molten lava and rocks']),
    'desert': (0, 133, ['a desert with sand dunes', 'a dry rocky canyon', 'a sandstorm in the desert']),
    'snow': (0, 264, ['a snowy landscape', 'ice and snow, frozen land', 'winter scene covered with snow']),
    'highsky': (0, 128, ['high up in the sky above the clouds', 'flying through the clouds', 'a view from high in the air']),
    'space': (0, 70, ['outer space with stars and planets', 'floating in space', 'a galaxy', 'a sky full of stars']),
    'town': (0, 292, ['a city street with buildings', 'a modern city skyline', 'a small village with houses', 'old town rooftops']),
    'stone': (0, 116, ['ancient ruins', 'an old stone temple', 'a castle', 'a medieval fortress or palace']),
    'indoors': (0, 294, ['inside a room of a house', 'an indoor scene with furniture', 'a living room or bedroom']),
    'machines': (0, 83, ['a laboratory with machines', 'a factory with pipes', 'high tech machinery and computers']),
    'arena': (0, 73, ['a battle in a stadium arena', 'on a stage with spotlights', 'a crowd in a stadium']),
    'bluesky': (0, 239, ['a bright blue sky with white clouds', 'a sunny day', 'clear blue sky']),
    'sunset': (0, 0, ['a sunset with an orange sky', 'evening glow, golden hour', 'the sun going down']),
    'night': (0, 250, ['a scene at night', 'dark night sky with stars', 'nighttime']),
    'moon': (0, 139, ['a big full moon', 'a crescent moon in the night sky', 'moonlight']),
    'rain': (0, 0, ['a rainy day', 'rain falling', 'puddles and raindrops, umbrella']),
    'storm': (0, 224, ['a thunderstorm with lightning', 'lightning bolts in a dark sky', 'stormy clouds']),
    'rainbow': (0, 0, ['a rainbow in the sky', 'rainbow colors', 'a colorful rainbow']),
    'blossom': (0, 0, ['cherry blossoms', 'pink sakura petals falling', 'a cherry tree in bloom']),
    'autumn': (0, 81, ['autumn leaves', 'a forest in fall colors', 'red and orange maple leaves']),
    'festival': (0, 0, ['fireworks at a festival', 'christmas decorations', 'a party with lanterns, halloween pumpkins']),
    'sleeping': (0, 113, ['a sleeping pokemon', 'taking a nap', 'sleeping with closed eyes']),
    'food': (0, 190, ['eating food', 'delicious food on a table', 'eating a fruit or a berry']),
    'friends': (241, 501, ['several pokemon together as friends', 'two pokemon side by side', 'a group of happy pokemon']),
    'crowd': (0, 126, ['a huge crowd of many pokemon', 'lots of pokemon gathered', 'a swarm']),
    'person': (0, 253, ['a pokemon trainer with a pokemon', 'a person and a pokemon together', 'a girl or a boy with a pokemon']),
    'flying': (817, 905, ['a pokemon flying in the air', 'soaring with spread wings', 'gliding through the sky']),
    'swimming': (491, 804, ['a pokemon swimming in water', 'swimming under water', 'splashing in the water']),
    'battle': (834, 1635, ['a pokemon using a powerful attack', 'fierce battle with energy blast', 'attacking with fire or lightning']),
    'spooky': (212, 338, ['spooky and eerie, haunted', 'a creepy ghost in the dark', 'a haunted house or graveyard']),
    'closeup': (0, 302, ['a close-up portrait of a face', 'extreme close up of the head', 'a face filling the frame']),
    'wide': (0, 151, ['a vast landscape with a tiny pokemon', 'a small figure in wide scenery', 'a panoramic view']),
    'watercolor': (0, 219, ['a watercolor painting', 'soft watercolor wash', 'delicate watercolor illustration']),
    'crayon': (0, 369, ['a crayon drawing', 'a colored pencil drawing', "a child's drawing with pastels"]),
    'flat': (214, 294, ['flat graphic design illustration', 'minimalist vector art with bold shapes', 'a pop art poster']),
    'clay': (230, 270, ['a clay figure', 'a handmade felt or plush doll', 'a diorama made of clay, craft']),
    '3d': (665, 665, ['a 3d render, computer graphics', 'cgi pokemon model', 'a glossy 3d rendered character']),
    'prism': (287, 328, ['a picture entirely in rainbow colors', 'rainbow gradient holographic illustration', 'pastel rainbow colored line art']),
    'gold': (0, 43, ['a picture entirely in gold', 'golden metallic engraving, all gold', 'gold foil line art of a character']),
}
# Scenes too large to look at every one: the share that clearly shows the scene, from a last random sample of pictures
# nobody had seen. Arguable ones count as wrong. In all other scenes (0 above) every sure one was looked at.
CHECKED = {'forest': 0.92, 'meadow': 0.92, 'flowers': 0.97, 'underwater': 0.89, 'friends': 0.96, 'flying': 0.92,
           'swimming': 0.89, 'battle': 0.96, 'spooky': 0.9, 'flat': 0.88, 'clay': 0.95, '3d': 0.83, 'prism': 0.97}
# Pictures that fit any words at all shouldn't lead every list.
ANY = ['an illustration of a pokemon', 'a pokemon trading card illustration', 'a picture', 'a drawing of a creature', 'a cartoon character']


class Artworks:
    """The artworks that have been embedded: keys, picture ids and crops in one order, and their vectors."""
    def __init__(self, catalog, out):
        parts = [np.load(f) for f in sorted(out.glob('emb-????.npz'))]
        at, n = {}, 0
        for p in parts:
            for i in p['ids']: at[str(i)] = n; n += 1
        vectors = np.concatenate([p['emb'] for p in parts]).astype(np.float32)
        chosen = [(k, i, b, c) for k, (i, b, c) in paintings(catalog, out / 'windows.npz').items() if i in at]
        self.keys, self.pictures, self.boxes, self.clean = map(list, zip(*chosen))
        self.raw = vectors[[at[i] for i in self.pictures]]
        self.raw /= np.linalg.norm(self.raw, axis=1, keepdims=True)
        self.vectors = self.raw - self.raw.mean(0)
        self.vectors /= np.linalg.norm(self.vectors, axis=1, keepdims=True)
        self.at = {k: n for n, k in enumerate(self.keys)}


def words_fit(raw):
    """How well each scene's phrases fit each artwork, one column a scene."""
    z = np.load(WORDS)
    assert list(z['scenes']) == list(SCENES), 'scene_words.npz is out of date: run "scenes.py words"'
    s = raw @ z['vectors'].astype(np.float32).T
    s = s - .5 * (raw @ z['any'].astype(np.float32).T).mean(1, keepdims=True) - .5 * s.mean(1, keepdims=True)
    return (s - s.mean(0)) / s.std(0, ddof=1)


def fit(X, y, w, strength):
    import torch
    W, b = torch.zeros(X.shape[1], requires_grad=True), torch.zeros(1, requires_grad=True)
    opt = torch.optim.LBFGS([W, b], max_iter=80, line_search_fn='strong_wolfe')
    def step():
        opt.zero_grad()
        loss = (torch.nn.functional.binary_cross_entropy_with_logits(X @ W + b, y, reduction='none') * w).sum() / w.sum() + strength * (W @ W)
        loss.backward()
        return loss
    opt.step(step)
    return W.detach(), b.detach()


def order(score, y):
    """Average precision: 1 when every right one comes before every wrong one."""
    import torch
    y = y[torch.argsort(-score)]
    return float((torch.cumsum(y, 0) / torch.arange(1, len(y) + 1) * y).sum() / max(1, y.sum()))


def learn(arts, apart, out):
    import torch
    labels = json.loads(LABELS.read_text())
    E, Z = torch.tensor(arts.vectors), torch.tensor(words_fit(arts.raw))
    scores = []
    for k, scene in enumerate(SCENES):
        seen = [(arts.at[a], v) for word, v in (('yes', 1.), ('maybe', None), ('no', 0.)) for a in labels[scene][word] if a in arts.at]
        rng = np.random.default_rng(zlib.crc32(scene.encode()))
        # Everything else: random artworks that the phrases don't fit, with little weight.
        known = {n for n, _ in seen}
        others = [int(n) for n in rng.choice(np.where(Z[:, k].numpy() < .2)[0], 3000, replace=False) if int(n) not in known]
        X = lambda ix: torch.cat([E[ix] * 8, Z[ix, k:k + 1] * .5], 1)
        y = torch.tensor([v or 0. for _, v in seen])
        w = torch.tensor([.4 if v is None else 1. for _, v in seen])
        yes = float(y.sum())
        mine, rest = X([n for n, _ in seen]), X(others)
        y0, w0 = torch.zeros(len(others)), torch.full((len(others),), max(20., yes * 1.5) / len(others))
        fold = torch.tensor(np.random.default_rng(5).permutation(len(seen)) % 5)
        best = None
        for strength in (3e-4, 1e-3, 3e-3, 1e-2):
            s = torch.zeros(len(seen))
            for f in range(5):
                t = fold != f
                W, b = fit(torch.cat([mine[t], rest]), torch.cat([y[t], y0]), torch.cat([w[t], w0]), strength)
                s[~t] = mine[~t] @ W + b
            o = order(s, y)
            if best is None or o > best[0] + .002: best = (o, strength)
        W, b = fit(torch.cat([mine, rest]), torch.cat([y, y0]), torch.cat([w, w0]), best[1])
        s = (X(list(range(len(arts.keys)))) @ W + b).numpy()
        s[apart] = -99      # symbols, halves of a picture and pictures on their side show no scene
        scores.append(s)
        print(f'{scene:11} looked at {len(seen):4}, true {int(yes):4}, order {best[0]:.2f}, said yes to {(s > 0).sum():5}', flush=True)
    np.savez(out / 'scenes.npz', keys=np.array(arts.keys), scenes=np.array(list(SCENES)), score=np.stack(scores, 1).astype(np.float32))


def sheet(arts, scene, out, pictures, spread, height=112, width=1560):
    """The first 48 that nobody has looked at, or 48 spread over everything the classifier says yes to."""
    from PIL import Image, ImageDraw, ImageFont
    z = np.load(out / 'scenes.npz')
    s = z['score'][:, list(z['scenes']).index(scene)]
    seen = {a for v in json.loads(LABELS.read_text())[scene].values() for a in v}
    new = [n for n in np.argsort(-s) if arts.keys[n] not in seen]
    if spread:
        new = [n for n in new if s[n] > 0]
        new = [new[k] for k in np.unique(np.linspace(0, len(new) - 1, 48).round().astype(int))]
    rows, row, x = [], [], 0
    for n, a in enumerate(new[:48], 1):
        file = next(p for p in (pictures / f'{arts.pictures[a]}.avif', pictures / f'{arts.pictures[a]}.jpg') if p.exists())
        im = illustration(file, arts.boxes[a])
        im = im.resize((max(40, min(210, round(im.width * height / im.height))), height))
        if x + im.width > width: rows.append(row); row, x = [], 0
        row.append((n, x, im)); x += im.width + 3
    page = Image.new('RGB', (width, (len(rows) + 1) * (height + 3)), 'white')
    draw = ImageDraw.Draw(page)
    for r, row in enumerate(rows + [row]):
        for n, x, im in row:
            page.paste(im, (x, r * (height + 3)))
            draw.text((x + 3, r * (height + 3)), str(n), fill='white', stroke_width=3, stroke_fill='black', font=ImageFont.load_default(14))
    (out / 'sheets').mkdir(exist_ok=True)
    page.save(out / 'sheets' / f'{scene}.jpg', quality=88)
    (out / 'sheets' / f'{scene}.json').write_text(json.dumps([arts.keys[a] for a in new[:48]]))
    print(out / 'sheets' / f'{scene}.jpg')


def note(scene, out, yes, maybe):
    shown = json.loads((out / 'sheets' / f'{scene}.json').read_text())
    labels = json.loads(LABELS.read_text())
    pick = lambda s: {shown[int(n) - 1] for n in s.split(',') if n}
    answers = {'yes': pick(yes), 'maybe': pick(maybe) - pick(yes)}
    answers['no'] = set(shown) - answers['yes'] - answers['maybe']
    for word in ('yes', 'maybe', 'no'):
        labels[scene][word] = sorted((set(labels[scene][word]) - set(shown)) | answers[word])
    save(labels)


def save(labels):
    lines = [f' "{s}": {{\n' + ',\n'.join(f'  "{w}": {json.dumps(sorted(labels[s][w]), ensure_ascii=False)}' for w in ('yes', 'maybe', 'no')) + '\n }' for s in SCENES]
    LABELS.write_text('{\n' + ',\n'.join(lines) + '\n}\n')


def words(model, tokenizer):
    import onnxruntime
    from tokenizers import Tokenizer
    tok, net = Tokenizer.from_file(str(tokenizer)).compile(), onnxruntime.InferenceSession(str(model), providers=['CPUExecutionProvider'])
    def vector(phrase):
        out = net.run(None, {net.get_inputs()[0].name: np.array([tok.encode(phrase.lower()).ids], np.int64)})
        v = [o for o in out if o.ndim == 2][-1][0].astype(np.float32)
        return v / np.linalg.norm(v)
    unit = lambda v: v / np.linalg.norm(v)
    np.savez_compressed(WORDS, scenes=np.array(list(SCENES)), vectors=np.stack([unit(np.mean([vector(p) for p in v[2]], 0)) for v in SCENES.values()]).astype(np.float16),
                        any=np.stack([vector(p) for p in ANY]).astype(np.float16))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['learn', 'sheet', 'note', 'words'])
    ap.add_argument('--catalog', type=pathlib.Path)
    ap.add_argument('--out', type=pathlib.Path, help='where compute_artwork.py put its files')
    ap.add_argument('--pictures', type=pathlib.Path)
    ap.add_argument('--scene', choices=list(SCENES))
    ap.add_argument('--spread', action='store_true')
    ap.add_argument('--yes', default='')
    ap.add_argument('--maybe', default='')
    ap.add_argument('--model', type=pathlib.Path)
    ap.add_argument('--tokenizer', type=pathlib.Path)
    a = ap.parse_args()
    if a.what == 'words': return words(a.model, a.tokenizer)
    if a.what == 'note': return note(a.scene, a.out, a.yes, a.maybe)
    arts = Artworks(a.catalog, a.out)
    if a.what == 'sheet': return sheet(arts, a.scene, a.out, a.pictures, a.spread)
    import sqlite3
    from find_artwork import partial
    rows = sqlite3.connect(a.catalog).execute('SELECT COALESCE(c.painting_id, c.id), c.name, c.card_type, t.body FROM cards c LEFT JOIN card_text t ON t.card_id=c.id')
    apart = {k for k, name, typ, body in rows if partial(name, typ, json.loads(body).get('stage') if body else None)}
    learn(arts, np.array([k in apart for k in arts.keys]), a.out)


if __name__ == '__main__':
    sys.exit(main())
