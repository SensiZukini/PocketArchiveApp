#!/usr/bin/env python3
"""Contact sheets for reviewing artwork tags by eye before any tag is published.

For each tag, the threshold is set so the top --top pictures pass; then --n pictures are drawn at random
from everything that passes (not just the best scores), so the reviewer's hit count estimates the precision
of the whole published set. Writes <out>/<tag>.jpg (numbered illustration crops) and <out>/thresholds.json.

    python pipeline/tag_contact_sheets.py --root "<Pocket Archiveq>" --artwork derived/artwork --out review/
The reviewer then writes review.json {tag: {"precision": hits/n, "threshold": t}} for enrich --tag-review.
"""
import argparse, json, pathlib, random, sys
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from enrich_catalog import TAGS          # noqa: E402  one tag list for scoring and review
from compute_artwork import ART_BOX      # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--artwork', required=True, type=pathlib.Path)
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--top', type=int, default=600)
    ap.add_argument('--n', type=int, default=30)
    a = ap.parse_args()
    prob = np.load(a.artwork / 'tag-probs.npy').astype(np.float32)
    ids = json.loads((a.artwork / 'tag-ids.json').read_text())
    dirs = [a.root / 'pokemon_images_hf960' / 'images', a.root / 'pokemon_images_480' / 'images']
    a.out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(0)
    thresholds = {}
    for ti, (tag, _, label, _) in enumerate(TAGS):
        col = prob[:, ti]
        thr = float(np.sort(col)[-a.top])
        passing = list(np.nonzero(col >= thr)[0])
        pick = rng.sample(passing, min(a.n, len(passing)))
        cols, cw, ch = 6, 200, 130
        sheet = Image.new('RGB', (cols * cw, ((len(pick) + cols - 1) // cols) * ch), 'white')
        d = ImageDraw.Draw(sheet)
        for n, k in enumerate(pick):
            p = next((q / f'{ids[k]}.avif' for q in dirs if (q / f'{ids[k]}.avif').exists()), None)
            if p is None: continue
            im = Image.open(p); w, h = im.size
            art = im.crop((int(w * ART_BOX[0]), int(h * ART_BOX[1]), int(w * ART_BOX[2]), int(h * ART_BOX[3]))).convert('RGB')
            art.thumbnail((cw - 6, ch - 6))
            x, y = (n % cols) * cw, (n // cols) * ch
            sheet.paste(art, (x + 3, y + 3))
            d.rectangle((x + 3, y + 3, x + 27, y + 21), fill='black'); d.text((x + 6, y + 5), str(n + 1), fill='white')
        sheet.save(a.out / f'{tag}.jpg', quality=80)
        thresholds[tag] = {'label': label, 'threshold': thr, 'passing': len(passing), 'sampled': len(pick)}
        print(tag, f'thr={thr:.4f}', len(passing))
    (a.out / 'thresholds.json').write_text(json.dumps(thresholds, indent=1))


if __name__ == '__main__':
    main()
