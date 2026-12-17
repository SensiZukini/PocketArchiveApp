#!/usr/bin/env python3
"""Scanner evaluation set and reference baseline (scanner_ref.py), run locally and in CI.

    sample   pick the evaluation pictures from a local catalog and write the sample list (no results yet)
    run      fetch each picture (local folder or the public CardCorpus mirror, checked by SHA-256), composite it into a
             synthetic photo with a known quad, run the numpy reference, write <out>/NNN.png + <out>/expected.json
             and, with --compare, check the results against a committed baseline

Positives are English/Japanese catalog pictures. LEAKAGE: they are in the scanner's own index, so top-1 here measures
the port and its robustness to the synthetic distortions, NOT accuracy on real photos. Negatives are the local
pictures the index does not hold (card backs, cards the index lacks): the right answer is "no match".

    python -I pipeline/scanner_eval.py sample --catalog <catalog.sqlite> --index-rows <hf>/index/rows.json --images <root>/pokemon_images_480/images --out pipeline/scanner_baseline.json
    python -I pipeline/scanner_eval.py run --baseline pipeline/scanner_baseline.json --scanner <scanner-pack> --images <dir> --out <dir> [--write-baseline]
"""
import argparse, hashlib, json, pathlib, random, sqlite3, statistics, sys, time, urllib.request

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import scanner_ref as R

MIRROR = 'https://img.cardcorpus.com/s1/480/{}.avif'
CANVAS = (1200, 900)


def sample(a):
    db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
    rows = db.execute("""SELECT c.id, i.image_id, i.sha256 FROM cards c JOIN images i ON i.image_id = c.image_id
                         WHERE c.image_exact = 1 AND i.source = 'cardcorpus-img-480' ORDER BY c.id""").fetchall()
    rng = random.Random(a.seed)
    pos = [{'kind': 'positive', 'truth': cid, 'picture': iid, 'sha256': h} for cid, iid, h in rng.sample(rows, a.n)]
    indexed = set(json.loads(pathlib.Path(a.index_rows).read_text()))
    neg = []
    for p in sorted(pathlib.Path(a.images).glob('*.avif')):
        if p.stem not in indexed:
            neg.append({'kind': 'negative', 'truth': None, 'picture': p.stem, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()})
    out = {'seed': a.seed, 'canvas': CANVAS, 'samples': pos + neg}
    pathlib.Path(a.out).write_text(json.dumps(out, indent=1), encoding='utf-8')
    print(f'{len(pos)} positives, {len(neg)} negatives')


def picture(s, images, cache):
    p = pathlib.Path(images) / f"{s['picture']}.avif" if images else None
    if not (p and p.exists()):
        p = pathlib.Path(cache) / f"{s['picture']}.avif"
        if not p.exists():
            p.parent.mkdir(parents=True, exist_ok=True)
            # the mirror refuses Python's default User-Agent
            req = urllib.request.Request(MIRROR.format(s['picture']), headers={'User-Agent': 'pocket-archive-scanner-eval/1.0'})
            with urllib.request.urlopen(req) as r:
                p.write_bytes(r.read())
    data = p.read_bytes()
    if hashlib.sha256(data).hexdigest() != s['sha256']:
        raise SystemExit(f"{s['picture']}: checksum mismatch")
    return Image.open(p).convert('RGB')


def compose(card, rng):
    """A synthetic photo: the card warped onto a plain background (rotation, perspective, sometimes upside down),
    a glare band and blur. -> (image, quad TL TR BR BL in photo pixels)."""
    W, H = CANVAS
    bg = tuple(rng.randint(40, 210) for _ in range(3))
    cw = rng.uniform(300, 420); ch = cw * 88 / 63
    ang = np.radians(rng.uniform(-25, 25) + (180 if rng.random() < 0.25 else 0))
    cx, cy = rng.uniform(0.4, 0.6) * W, rng.uniform(0.42, 0.58) * H
    rect = np.array([[-cw / 2, -ch / 2], [cw / 2, -ch / 2], [cw / 2, ch / 2], [-cw / 2, ch / 2]])
    rot = np.array([[np.cos(ang), -np.sin(ang)], [np.sin(ang), np.cos(ang)]])
    quad = rect @ rot.T + [cx, cy] + np.array([[rng.uniform(-1, 1), rng.uniform(-1, 1)] for _ in range(4)]) * 0.06 * cw
    card = card.resize((630, 880), Image.BICUBIC)
    m = R.homography(quad, [(0, 0), (630, 0), (630, 880), (0, 880)])   # photo -> card, what PIL's PERSPECTIVE wants
    coeffs = (m / m[2, 2]).flatten()[:8].tolist()
    warped = card.transform(CANVAS, Image.PERSPECTIVE, coeffs, Image.BICUBIC)
    mask = Image.new('L', card.size, 255).transform(CANVAS, Image.PERSPECTIVE, coeffs, Image.BILINEAR)
    img = Image.new('RGB', CANVAS, bg)
    img.paste(warped, (0, 0), mask)
    d = ImageDraw.Draw(img, 'RGBA')
    gx = rng.randint(0, W)
    d.polygon([(gx, 0), (gx + 90, 0), (gx - 150, H), (gx - 240, H)], fill=(255, 255, 255, rng.randint(25, 80)))
    return img.filter(ImageFilter.GaussianBlur(rng.uniform(0, 1.5))), quad


def run(a):
    base = json.loads(pathlib.Path(a.baseline).read_text(encoding='utf-8'))
    out = pathlib.Path(a.out); out.mkdir(parents=True, exist_ok=True)
    matcher, index = R.Matcher(pathlib.Path(a.scanner) / 'matcher.safetensors'), R.Index(a.scanner)
    floor = json.loads((pathlib.Path(a.scanner) / 'config.json').read_text())['sim_floor']
    results, lat = [], []
    samples = base['samples'][:a.limit] if a.limit else base['samples']
    for i, s in enumerate(samples):
        rng = random.Random(f"{base['seed']}:{i}")
        img, quad = compose(picture(s, a.images, a.cache), rng)
        name = f'{i:03d}.png'
        img.save(out / name)
        t = time.perf_counter()
        cands, turn, _ = R.scan(np.asarray(img), quad, matcher, index)
        lat.append(time.perf_counter() - t)
        top = cands[0][0]; sure = cands[0][1] >= floor
        results.append({'file': name, 'kind': s['kind'], 'truth': s['truth'], 'quad': np.round(quad, 3).tolist(), 'turn': turn,
                        'top': [[p, round(v, 5)] for p, v in cands],
                        'top1': s['kind'] == 'positive' and sure and top == s['truth'],
                        'top3': s['kind'] == 'positive' and s['truth'] in [p for p, _ in cands[:3]],
                        'above_floor': sure})
        print(i, s['truth'], top, round(cands[0][1], 3), flush=True)
    P = [r for r in results if r['kind'] == 'positive']; N = [r for r in results if r['kind'] == 'negative']
    summary = {
        'kind': 'SYNTHETIC: catalog pictures composited into photos; positives are in the scanner index (leakage), '
                'so this measures the port and distortion robustness, not real-photo accuracy',
        'reference': 'pipeline/scanner_ref.py (numpy), known quad (no detector)', 'release': '2026-12-16',
        'positives': len(P), 'negatives': len(N), 'sim_floor': floor,
        'top1': round(sum(r['top1'] for r in P) / max(len(P), 1), 4),
        'top3': round(sum(r['top3'] for r in P) / max(len(P), 1), 4),
        'wrong_language': round(sum(r['top'][0][0].split('/')[0] != r['truth'].split('/')[0] for r in P) / max(len(P), 1), 4),
        'wrong_set': round(sum(r['top'][0][0].rsplit('/', 1)[0] != r['truth'].rsplit('/', 1)[0] for r in P) / max(len(P), 1), 4),
        'below_floor_positives': round(sum(not r['above_floor'] for r in P) / max(len(P), 1), 4),
        'false_accept_negatives': round(sum(r['above_floor'] for r in N) / max(len(N), 1), 4),
        'latency_s_median': round(statistics.median(lat), 3), 'device': a.device,
    }
    (out / 'expected.json').write_text(json.dumps({'summary': summary, 'results': results}, indent=1), encoding='utf-8')
    print(json.dumps(summary, indent=1))
    if a.write_baseline:
        base.update({'summary': summary, 'results': [{k: r[k] for k in ('file', 'truth', 'top', 'turn')} for r in results]})
        pathlib.Path(a.baseline).write_text(json.dumps(base, indent=1, ensure_ascii=False), encoding='utf-8')
    if a.compare:
        ref = {r['file']: r for r in base.get('results', [])}
        same = [ref[r['file']]['top'][0][0] == r['top'][0][0] for r in results if r['file'] in ref]
        rate = sum(same) / max(len(same), 1)
        print(f'top-1 agreement with the committed baseline: {sum(same)}/{len(same)} = {rate:.4f}')
        if not same or rate < 0.97:
            raise SystemExit('reference run in this environment disagrees with the committed baseline')


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd', required=True)
    s = sub.add_parser('sample')
    s.add_argument('--catalog', required=True); s.add_argument('--index-rows', required=True); s.add_argument('--images', required=True)
    s.add_argument('--n', type=int, default=150); s.add_argument('--seed', type=int, default=20261217); s.add_argument('--out', required=True)
    r = sub.add_parser('run')
    r.add_argument('--baseline', required=True); r.add_argument('--scanner', required=True); r.add_argument('--out', required=True)
    r.add_argument('--images'); r.add_argument('--cache', default='scanner-pictures'); r.add_argument('--limit', type=int)
    r.add_argument('--device', default='CPU'); r.add_argument('--write-baseline', action='store_true'); r.add_argument('--compare', action='store_true')
    a = ap.parse_args()
    sample(a) if a.cmd == 'sample' else run(a)


if __name__ == '__main__':
    main()
