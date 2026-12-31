#!/usr/bin/env python3
"""Colours and SigLIP 2 embeddings of the card illustrations, on a processor alone. find_artwork.py has to run first:
only the illustration counts here, never the frame, the text box or the Pokémon's type.

One picture stands for a painting, because reprints and other languages show the same illustration: the one whose crop is
clean and largest. Outputs (in --out; pictures already in a file there are skipped; nothing here goes into the git repo):
    emb-NNNN.npz   ids (picture ids), emb (N x 1152 float16, unit length)
    pal-NNNN.npz   ids, pal (N x 6 x 4: r, g, b, share), hue (N x len(COLORS): how much of the picture is that colour),
                   look (N x 3: lightness, colourfulness, spread of the hues, each 0...1)
scenes.py and build_artwork.py turn them into scenes, colours and look-alikes.

    pip install torch timm safetensors pillow numpy     (Pillow 11.3 or later reads AVIF)
    python pipeline/compute_artwork.py emb --pictures <folder> --catalog catalog.sqlite --model model.safetensors --out derived
    python pipeline/compute_artwork.py pal --pictures <folder> --catalog catalog.sqlite --out derived
Model: timm/vit_so400m_patch16_siglip_256.v2_webli on Hugging Face (SigLIP 2, Apache-2.0).
"""
import argparse, pathlib, sqlite3, sys
from multiprocessing import Pool
import numpy as np
from PIL import Image

CHUNK = 1024
SIZE = 256
COLORS = ['red', 'orange', 'yellow', 'lime', 'green', 'teal', 'sky', 'blue', 'purple', 'lilac', 'pink', 'brown', 'cream', 'white', 'gray', 'black']


def paintings(catalog, windows):
    """painting (or the card itself, where the source names none) -> the picture that stands for it, and its crop."""
    z = np.load(windows)
    box = {str(i): (tuple(map(float, b)), int(c)) for i, b, c in zip(z['ids'], z['box'], z['clean'])}
    best = {}
    for art, image, released in sqlite3.connect(catalog).execute(
            'SELECT COALESCE(painting_id, id), image_id, COALESCE(released_sort, \'\') FROM cards WHERE image_exact=1 ORDER BY released_sort, id'):
        if image not in box: continue
        (x, y, w, h), clean = box[image]
        rank = (clean, round(w * h, 2))
        if art not in best or rank > best[art][0]: best[art] = (rank, image, (x, y, w, h), clean)
    return {a: (i, b, c) for a, (_, i, b, c) in best.items()}


def illustration(path, box):
    im = Image.open(path).convert('RGB')
    w, h = im.size
    x, y, bw, bh = box
    return im.crop((round(x * w), round(y * h), round((x + bw) * w), round((y + bh) * h)))


def oklab(rgb):
    c = rgb / 255
    c = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    lms = np.cbrt(c @ np.array([[.4122214708, .2119034982, .0883024619], [.5363325363, .6806995451, .2817188376], [.0514459929, .1073969566, .6299787005]]))
    return lms @ np.array([[.2104542553, 1.9779984951, .0259040371], [.7936177850, -2.4285922050, .7827717662], [-.0040720468, .4505937099, -.8086757660]])


def named(lab):
    """Which of COLORS every pixel is, by how it looks (OKLab): hue where there is colour, lightness where there is none."""
    L, C, h = lab[:, 0], np.hypot(lab[:, 1], lab[:, 2]), np.degrees(np.arctan2(lab[:, 2], lab[:, 1])) % 360
    out = np.full(len(L), -1)
    def put(name, mask): out[(out < 0) & mask] = COLORS.index(name)
    put('black', (L < .24) | ((L < .33) & (C < .035)))
    put('white', (L > .92) & (C < .03))
    put('cream', (L > .80) & (C >= .02) & (C < .085) & (h > 50) & (h < 112))
    put('gray', C < .032)
    warm = (h > 20) & (h < 108)
    put('brown', warm & (L < .66) & (C < .135) & ~((h < 32) & (C > .11)))
    put('pink', ((h >= 325) | (h < 18)) & (L > .66) | (h >= 325) & (h < 352) & (L > .52))
    put('pink', (h >= 18) & (h < 40) & (L > .76) & (C < .13))
    put('purple', (h >= 325) & (h < 342))
    put('red', (h >= 342) | (h < 38))
    put('orange', h < 74)
    put('yellow', (h < 112) & (L > .55))
    put('lime', (h < 132) & (L > .6))
    put('green', h < 163)
    put('teal', h < 215)
    put('sky', (h < 275) & (L > .68))
    put('blue', (h < 283) & (L <= .68))
    put('lilac', L > .68)
    put('purple', h < 325)
    out[out < 0] = COLORS.index('gray')
    return out


def palette(img, k=6, rounds=12):
    """The six colours that describe a picture best, biggest first, and how much of it is each named colour."""
    rgb = np.asarray(img.resize((72, 54), Image.BOX), np.float64).reshape(-1, 3)
    lab = oklab(rgb)
    # Start from the most different colours there are, so a small bright spot isn't averaged into the background.
    cent = [lab.mean(0)]
    far = ((lab - cent[0]) ** 2).sum(1)
    for _ in range(k - 1):
        cent.append(lab[int(far.argmax())]); far = np.minimum(far, ((lab - cent[-1]) ** 2).sum(1))
    cent = np.array(cent)
    for _ in range(rounds):
        who = ((lab[:, None] - cent[None]) ** 2).sum(2).argmin(1)
        cent = np.array([lab[who == j].mean(0) if (who == j).any() else cent[j] for j in range(k)])
    share = np.bincount(who, minlength=k) / len(who)
    pal = np.array([[*(np.median(rgb[who == j], 0) if share[j] else (0, 0, 0)), share[j]] for j in np.argsort(-share)])
    hue = np.bincount(named(lab), minlength=len(COLORS)) / len(lab)
    C = np.hypot(lab[:, 1], lab[:, 2]); a = np.arctan2(lab[:, 2], lab[:, 1])
    bins = np.histogram(a, 12, (-np.pi, np.pi), weights=np.where(C > .05, C, 0))[0]
    p = bins / max(bins.sum(), 1e-6)
    spread = float(-(p[p > 0] * np.log(p[p > 0])).sum() / np.log(12))
    return pal, hue, (lab[:, 0].mean(), min(C.mean() / .2, 1), spread)


def colours(job):
    return palette(illustration(*job))


def square(job):
    im = illustration(*job).resize((SIZE, SIZE), Image.BICUBIC)
    return (np.asarray(im, np.float32) / 127.5 - 1).transpose(2, 0, 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['emb', 'pal'])
    ap.add_argument('--pictures', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path, help='build_catalog.py output')
    ap.add_argument('--out', required=True, type=pathlib.Path, help='where find_artwork.py put windows.npz')
    ap.add_argument('--model', type=pathlib.Path)
    a = ap.parse_args()
    arts = paintings(a.catalog, a.out / 'windows.npz')
    file = lambda i: next(p for p in (a.pictures / f'{i}.jpg', a.pictures / f'{i}.avif') if p.exists())
    boxes = {i: b for i, b, _ in arts.values()}
    before = sorted(a.out.glob(f'{a.what}-????.npz'))
    ids = sorted(set(boxes) - {str(i) for f in before for i in np.load(f)['ids']})
    first = int(before[-1].stem[-4:]) + 1 if before else 0
    if a.what == 'emb':
        import timm, torch
        from safetensors.torch import load_file
        model = timm.create_model('vit_so400m_patch16_siglip_256', num_classes=0).eval()
        model.load_state_dict(load_file(a.model))
        model = model.to(torch.bfloat16)
    with Pool(4 if a.what == 'pal' else 2) as pool:
        for n, c0 in enumerate(range(0, len(ids), CHUNK)):
            chunk = ids[c0:c0 + CHUNK]
            jobs = [(file(i), boxes[i]) for i in chunk]     # an unreadable picture stops the run
            if a.what == 'pal':
                r = pool.map(colours, jobs, chunksize=16)
                data = {'pal': np.array([x[0] for x in r], np.float32), 'hue': np.array([x[1] for x in r], np.float32), 'look': np.array([x[2] for x in r], np.float32)}
            else:
                out = []
                ready = pool.imap(square, jobs, chunksize=8)
                with torch.inference_mode():
                    for b0 in range(0, len(jobs), 16):
                        x = np.stack([next(ready) for _ in jobs[b0:b0 + 16]])
                        out.append(model(torch.from_numpy(x).to(torch.bfloat16)).float().numpy())
                e = np.concatenate(out)
                data = {'emb': (e / np.linalg.norm(e, axis=1, keepdims=True)).astype(np.float16)}
            dest = a.out / f'{a.what}-{first + n:04d}.npz'
            tmp = dest.with_suffix('.tmp.npz')
            np.savez(tmp, ids=np.array(chunk), **data); tmp.replace(dest)
            print(f'{a.what} {c0 + len(chunk)}/{len(ids)}', flush=True)


if __name__ == '__main__':
    sys.exit(main())
