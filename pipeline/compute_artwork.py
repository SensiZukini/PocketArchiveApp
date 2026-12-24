#!/usr/bin/env python3
"""Colour palettes and SigLIP 2 embeddings of the card illustrations, on a CPU, without torch.

Outputs (in --out; pictures already in a file there are skipped, so a new catalog only costs its new pictures; nothing
here goes into the git repo):
    emb-NNNN.npz   ids (picture ids), emb (N x 768 float16, unit length): one picture per painting, because reprints
                   and other languages of a painting show the same illustration
    pal-NNNN.npz   ids, pal (N x 5 x 4: r, g, b, weight): every card's main picture
enrich_catalog.py turns them into similar cards, colours and artwork tags.

    pip install onnxruntime pillow numpy     (Pillow 11.3 or later reads AVIF)
    python pipeline/compute_artwork.py emb --root <root> --catalog catalog.sqlite --model vision_model.onnx --out derived
    python pipeline/compute_artwork.py pal --root <root> --catalog catalog.sqlite --out derived
Model: onnx-community/siglip2-base-patch16-224-ONNX, onnx/vision_model.onnx (Apache-2.0).
"""
import argparse, pathlib, sqlite3, sys
import numpy as np
from PIL import Image

ART_BOX = (0.08, 0.10, 0.92, 0.55)   # illustration window of a standard card frame, as fractions
CHUNK = 1024
SIZE = 224


def illustration(path):
    im = Image.open(path).convert('RGB')
    w, h = im.size
    return im.crop((int(w * ART_BOX[0]), int(h * ART_BOX[1]), int(w * ART_BOX[2]), int(h * ART_BOX[3])))


def palette(img, k=5, iters=10):
    small = np.asarray(img.resize((48, 32), Image.BILINEAR), dtype=np.float32).reshape(-1, 3)
    rng = np.random.default_rng(0)
    cent = small[rng.choice(len(small), k, replace=False)]
    for _ in range(iters):
        lab = ((small[:, None, :] - cent[None]) ** 2).sum(-1).argmin(1)
        for j in range(k):
            m = small[lab == j]
            if len(m):
                cent[j] = m.mean(0)
    w = np.bincount(lab, minlength=k) / len(lab)
    order = np.argsort(-w)
    return np.concatenate([cent[order], w[order, None]], 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('what', choices=['emb', 'pal'])
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path, help='build_catalog.py output')
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--model', type=pathlib.Path)
    ap.add_argument('--threads', type=int, default=4)
    ap.add_argument('--part', default='0/1', help='i/n: this process does every n-th chunk')
    a = ap.parse_args()
    pics = a.root / 'pokemon_images_hf960' / 'images'
    # One picture per painting for the embeddings; a card whose painting the source doesn't name stands for itself.
    pick = 'MIN(image_id) FROM cards WHERE image_exact=1 GROUP BY COALESCE(painting_id, image_id)' if a.what == 'emb' else 'image_id FROM cards WHERE image_exact=1'
    ids = sorted({i for i, in sqlite3.connect(a.catalog).execute(f'SELECT {pick}')})
    a.out.mkdir(parents=True, exist_ok=True)
    before = sorted(a.out.glob(f'{a.what}-????.npz'))
    ids = sorted(set(ids) - {str(i) for f in before for i in np.load(f)['ids']})
    first = int(before[-1].stem[-4:]) + 1 if before else 0
    part, parts = map(int, a.part.split('/'))
    session = None
    if a.what == 'emb':
        import onnxruntime as ort
        so = ort.SessionOptions(); so.intra_op_num_threads = a.threads
        session = ort.InferenceSession(str(a.model), so, providers=['CPUExecutionProvider'])
    for n, c0 in enumerate(range(0, len(ids), CHUNK)):
        dest = a.out / f'{a.what}-{first + n:04d}.npz'
        if n % parts != part:
            continue
        chunk, out = ids[c0:c0 + CHUNK], []
        for b0 in range(0, len(chunk), 16):
            arts = [illustration(pics / f'{i}.avif') for i in chunk[b0:b0 + 16]]   # an unreadable picture stops the run
            if a.what == 'pal':
                out += [palette(im) for im in arts]
                continue
            x = np.stack([(np.asarray(im.resize((SIZE, SIZE), Image.BICUBIC), np.float32) / 127.5 - 1).transpose(2, 0, 1) for im in arts])
            e = session.run(['pooler_output'], {'pixel_values': x})[0]
            out += list(e / np.linalg.norm(e, axis=1, keepdims=True))
        tmp = dest.with_suffix('.tmp.npz')
        np.savez(tmp, ids=np.array(chunk), **{a.what: np.array(out, np.float16 if a.what == 'emb' else np.float32)})
        tmp.replace(dest)
        print(f'{a.what} {min(c0 + CHUNK, len(ids))}/{len(ids)}', flush=True)


if __name__ == '__main__':
    sys.exit(main())
