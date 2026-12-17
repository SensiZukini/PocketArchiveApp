#!/usr/bin/env python3
"""SYNTHETIC smoke baseline for the CardCorpus reference scanner (run locally, not in CI).

Takes a fixed, seeded sample of EN/JA catalog pictures, composites each onto a plain background with
rotation, perspective, blur and a glare band, runs `cardcorpus_scanner`, and reports top-1/top-3,
wrong-language, wrong-set, abstention rate and latency.

LEAKAGE WARNING: these pictures are in the scanner's own reference index, so the numbers measure that the
pipeline runs and how it handles the synthetic distortions, NOT real-photo accuracy. Never quote them as such.

    <venv>/python -I pipeline/scanner_baseline.py --root "C:/.../Pocket Archiveq" --catalog <catalog.sqlite> --n 60
"""
import argparse, io, json, pathlib, random, sqlite3, statistics, time
from PIL import Image, ImageDraw, ImageFilter


def distort(card: Image.Image, rng: random.Random) -> Image.Image:
    W, H = 1600, 1200
    bg = Image.new('RGB', (W, H), tuple(rng.randint(60, 200) for _ in range(3)))
    card = card.convert('RGB').resize((520, 726))
    card = card.rotate(rng.uniform(-25, 25), expand=True, fillcolor=bg.getpixel((0, 0)))
    x, y = rng.randint(100, W - card.width - 100), rng.randint(60, H - card.height - 60)
    bg.paste(card, (x, y))
    # mild perspective
    dx = rng.uniform(-60, 60)
    bg = bg.transform((W, H), Image.QUAD, (dx, 0, 0, H, W, H, W - dx, 0), Image.BICUBIC)
    d = ImageDraw.Draw(bg, 'RGBA')
    gx = rng.randint(0, W)
    d.polygon([(gx, 0), (gx + 120, 0), (gx - 200, H), (gx - 320, H)], fill=(255, 255, 255, rng.randint(30, 90)))
    return bg.filter(ImageFilter.GaussianBlur(rng.uniform(0, 1.8)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--catalog', required=True, type=pathlib.Path)
    ap.add_argument('--n', type=int, default=60)
    ap.add_argument('--seed', type=int, default=20261216)
    ap.add_argument('--out', type=pathlib.Path)
    a = ap.parse_args()
    from cardcorpus_scanner import Scanner  # imported late so --help works without the package

    db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
    rows = db.execute("""SELECT c.id, c.language, c.set_id, i.file, i.source FROM cards c JOIN images i ON i.image_id = c.image_id
                         WHERE c.image_exact = 1 ORDER BY c.id""").fetchall()
    rng = random.Random(a.seed)
    sample = rng.sample(rows, a.n)
    dirs = {'cardcorpus-img-480': a.root / 'pokemon_images_480' / 'images', 'cardcorpus-hf-960': a.root / 'pokemon_images_hf960' / 'images'}

    t0 = time.perf_counter(); scanner = Scanner.load(); load_s = time.perf_counter() - t0
    results, lat = [], []
    for cid, lang, sid, file, src in sample:
        img = distort(Image.open(dirs[src] / pathlib.Path(file).name), rng)
        buf = io.BytesIO(); img.save(buf, 'JPEG', quality=88); buf.seek(0)
        path = pathlib.Path(a.out or '.').resolve().parent / '_baseline_tmp.jpg'
        path.write_bytes(buf.getvalue())
        t = time.perf_counter(); r = scanner.scan(str(path)); lat.append(time.perf_counter() - t)
        cards = r.get('cards') or []
        cands = [c for c in (cards[0].get('candidates') if cards else []) or []
                 if str(c.get('print', '')).startswith(('english/', 'japanese/'))]   # out-of-scope languages dropped
        ids = [c['print'] for c in cands]
        quality = cards[0].get('quality') if cards else 'no_card'
        results.append({'truth': cid, 'language': lang, 'top': ids[:3], 'quality': quality,
                        'top1': bool(ids) and ids[0] == cid, 'top3': cid in ids[:3],
                        'wrong_language': bool(ids) and ids[0].split('/')[0] != cid.split('/')[0],
                        'wrong_set': bool(ids) and ids[0].rsplit('/', 1)[0] != sid})
        path.unlink(missing_ok=True)
    n = len(results)
    report = {
        'kind': 'SYNTHETIC smoke baseline, reference images in index (leakage); not real-photo accuracy',
        'scanner_version': '1.2.3', 'seed': a.seed, 'n': n, 'device': 'Windows CPU (development PC)', 'model_load_s': round(load_s, 2),
        'top1': sum(r['top1'] for r in results) / n, 'top3': sum(r['top3'] for r in results) / n,
        'wrong_language': sum(r['wrong_language'] for r in results) / n, 'wrong_set': sum(r['wrong_set'] for r in results) / n,
        'no_match_or_unsure': sum(r['quality'] in ('no_card', 'unsure', 'likely_wrong') for r in results) / n,
        'latency_s': {'median': round(statistics.median(lat), 3), 'p90': round(sorted(lat)[int(0.9 * n) - 1], 3)},
        'results': results,
    }
    out = a.out or pathlib.Path('scanner_baseline.json')
    out.write_text(json.dumps(report, indent=1, ensure_ascii=False), encoding='utf-8')
    print(json.dumps({k: v for k, v in report.items() if k != 'results'}, indent=1))


if __name__ == '__main__':
    main()
