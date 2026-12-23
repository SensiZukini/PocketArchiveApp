#!/usr/bin/env python3
"""Contact sheets for reviewing artwork tags by eye before any tag is published.

For each tag, the threshold is set so the --top best paintings pass; then --n of them are drawn at random (not just the
best scores), so the reviewer's hit count estimates the precision of the whole published set. Writes <out>/<tag>.jpg
(numbered illustration crops) and <out>/thresholds.json. A tag that misses can be tried again with a smaller --top.

    python pipeline/tag_contact_sheets.py --root "<Pocket Archiveq>" --catalog enriched.sqlite --artwork derived \\
        --text-model base_t.onnx --tokenizer tokenizer.json --out review/ [--top 400] [--tags forest,beach=100]
The reviewer then writes review.json {tag: {"precision": hits/n, "threshold": t}} for enrich --tag-review.
"""
import argparse, json, pathlib, random, sqlite3, sys
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from enrich_catalog import NO_SCENE, TAGS, chunks, tag_scores   # noqa: E402  the same tags and scores as the published ones
from compute_artwork import ART_BOX                   # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    for name in ('root', 'catalog', 'artwork', 'text-model', 'tokenizer', 'out'): ap.add_argument(f'--{name}', required=True, type=pathlib.Path)
    ap.add_argument('--top', type=int, default=400)
    ap.add_argument('--n', type=int, default=30)
    ap.add_argument('--tags', help='only these, comma separated, each with its own --top if wanted: forest,beach=100')
    a = ap.parse_args()
    ids, E = chunks(a.artwork, 'emb')
    objects = {i for i, in sqlite3.connect(a.catalog).execute(NO_SCENE)}
    score = tag_scores(E, a.text_model, a.tokenizer)
    score[[i in objects for i in ids]] = -1
    a.out.mkdir(parents=True, exist_ok=True)
    rng = random.Random(0)
    f = a.out / 'thresholds.json'
    thresholds = json.loads(f.read_text()) if f.exists() else {}
    tops = {t.partition('=')[0]: int(t.partition('=')[2] or a.top) for t in (a.tags or ','.join(t[0] for t in TAGS)).split(',')}
    for ti, (tag, _, label, _) in enumerate(TAGS):
        if tag not in tops: continue
        thr = float(np.sort(score[:, ti])[-tops[tag]])
        passing = np.nonzero(score[:, ti] >= thr)[0].tolist()
        pick = rng.sample(passing, min(a.n, len(passing)))
        cols, cw, ch = 6, 240, 160
        sheet = Image.new('RGB', (cols * cw, ((len(pick) + cols - 1) // cols) * ch), 'white')
        d = ImageDraw.Draw(sheet)
        for n, k in enumerate(pick):
            im = Image.open(a.root / 'pokemon_images_hf960' / 'images' / f'{ids[k]}.avif').convert('RGB'); w, h = im.size
            art = im.crop((int(w * ART_BOX[0]), int(h * ART_BOX[1]), int(w * ART_BOX[2]), int(h * ART_BOX[3])))
            art.thumbnail((cw - 6, ch - 6))
            x, y = (n % cols) * cw, (n // cols) * ch
            sheet.paste(art, (x + 3, y + 3))
            d.rectangle((x + 3, y + 3, x + 27, y + 21), fill='black'); d.text((x + 6, y + 5), str(n + 1), fill='white')
        sheet.save(a.out / f'{tag}.jpg', quality=85)
        thresholds[tag] = {'label': label, 'threshold': thr, 'passing': len(passing), 'sampled': len(pick)}
        print(tag, f'thr={thr:.4f}', len(passing))
    f.write_text(json.dumps(thresholds, indent=1))


if __name__ == '__main__':
    main()
