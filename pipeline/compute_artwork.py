#!/usr/bin/env python3
"""One pass over every local card picture: colour palette + SigLIP image embedding of the illustration.

Outputs (in --out, resumable by chunk; nothing here goes into the git repo):
    chunk-NNNN.npz   ids (picture ids), emb (N x D float16, unit length), pal (N x 5 x 4: r,g,b,weight)
Palette: k-means (k=5) on the illustration window, deterministic seed. Tags are scored later from the
embeddings by build_catalog.py (zero-shot text prompts), so prompts can change without re-running this.

    scanner-venv/Scripts/python -X utf8 pipeline/compute_artwork.py --root "<Pocket Archiveq>" --out PocketArchiveWork/derived/artwork
"""
import argparse, pathlib, sys
import numpy as np
from PIL import Image

ART_BOX = (0.08, 0.10, 0.92, 0.55)   # illustration window of a standard card frame, as fractions
CHUNK = 1024


def palette(img, k=5, iters=10):
    small = np.asarray(img.convert('RGB').resize((48, 32), Image.BILINEAR), dtype=np.float32).reshape(-1, 3)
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
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--limit', type=int, default=0)
    a = ap.parse_args()
    import torch, open_clip
    torch.set_num_threads(8)
    model, _, preprocess = open_clip.create_model_and_transforms('ViT-B-16-SigLIP', pretrained='webli')
    model.eval()
    files = {}
    for folder in (a.root / 'pokemon_images_480' / 'images', a.root / 'pokemon_images_hf960' / 'images'):
        for p in sorted(folder.glob('*.avif')):
            files.setdefault(p.stem, p)
    ids = sorted(files)[: a.limit or None]
    a.out.mkdir(parents=True, exist_ok=True)
    for c0 in range(0, len(ids), CHUNK):
        dest = a.out / f'chunk-{c0 // CHUNK:04d}.npz'
        if dest.exists():
            continue
        batch_ids, embs, pals = [], [], []
        part = ids[c0:c0 + CHUNK]
        for b0 in range(0, len(part), 32):
            tensors = []
            for iid in part[b0:b0 + 32]:
                try:
                    im = Image.open(files[iid]); im.load()
                except Exception as e:
                    print('skip', iid, e, file=sys.stderr); continue
                w, h = im.size
                art = im.crop((int(w * ART_BOX[0]), int(h * ART_BOX[1]), int(w * ART_BOX[2]), int(h * ART_BOX[3])))
                pals.append(palette(art)); tensors.append(preprocess(art.convert('RGB'))); batch_ids.append(iid)
            with torch.no_grad():
                e = model.encode_image(torch.stack(tensors))
                embs.append(torch.nn.functional.normalize(e, dim=-1).numpy().astype(np.float16))
        np.savez(dest, ids=np.array(batch_ids), emb=np.concatenate(embs), pal=np.array(pals, dtype=np.float32))
        print(f'{min(c0 + CHUNK, len(ids))}/{len(ids)}', flush=True)


if __name__ == '__main__':
    sys.exit(main())
