#!/usr/bin/env python3
"""The app's own scanner code against labelled photos, on Linux or macOS, with the release's original weights.

    swiftc -O -o scanner-check tools/scanner-check/main.swift PocketArchive/Scanner/{ScanGeometry,CardDetector,NumberReader,ScanIndex,ScanFusion,CardFinish,NumberLayers,CardScanner}.swift
    python tools/scanner-check/check.py --runner ./scanner-check --pack <build_scanner.py folder> --code <pokemon-card-scanner checkout> \\
        --weights <hf snapshot> --photos photos.json --out results.jsonl [--shard 0/4] \\
        [--finish resnet10t finish.pt --catalog catalog.sqlite]

photos.json: [{"file": path, "truth": "<set>/<card>", "guide": [l, t, r, b] as shares of the photo or null, "group": name}].
In a photo with several cards the one nearest the guide's middle counts, or without a guide the largest.
Prints how often the first answer, and one of the first five, is the labelled printing; and how often it was sure and wrong.
A photo with a "finish" (normal, holo or reverse) also counts how often that one is picked of those the card comes in.
"""
import argparse, collections, json, pathlib, sqlite3, struct, subprocess, sys, time

import numpy as np


class Models:
    """The release's PyTorch models through ONNX Runtime, exported once by the release's own code."""

    def __init__(self, weights, code, threads, finish=None):
        sys.path.insert(0, str(code))
        import onnxruntime, torch
        from cardcorpus_scanner import detector, number_reader, runtime, tower
        from cardcorpus_scanner.scanner import load_config
        torch.set_num_threads(threads)
        self.torch, self.export, m = torch, detector.export_tensor, pathlib.Path(weights) / 'models'
        cfg = load_config(weights)
        det = detector.build(cfg['detector']['model']); det.load_state_dict(tower.state_dict(m / 'detector.safetensors'))
        settings = json.loads((m / 'number-reader.json').read_text())
        crnn = number_reader.build(settings['charset']); crnn.load_state_dict(tower.state_dict(m / 'number-reader.safetensors'))
        spec, pick = cfg['embedder'], {**cfg['embedder'], **cfg['picker']['backbone'], 'size': list(cfg['picker']['size'])}
        go = lambda model, name, x, dyn: runtime.to_onnx(model, name, x, dyn, threads)
        self.detector = go(det.eval(), 'detector', torch.rand(1, 3, 1280, 960), {0: 'batch', 2: 'height', 3: 'width'})
        self.matcher = go(tower.load(m / 'matcher.safetensors', spec), 'matcher', torch.rand(4, 3, 224, 224), {0: 'batch'})
        self.picker = go(tower.load(m / 'picker.safetensors', pick), 'picker', torch.rand(1, 3, *pick['size']), {0: 'batch'})
        self.reader = go(crnn.eval(), 'number-reader', torch.rand(64, 1, 48, 384), {0: 'batch'})
        o = onnxruntime.SessionOptions(); o.intra_op_num_threads = threads
        self.language = onnxruntime.InferenceSession(str(m / 'language-classifier.onnx'), o, providers=['CPUExecutionProvider'])

        class Half(torch.nn.Module):   # the number reader up to its LSTM layers, as pipeline/build_scanner.py splits it
            def __init__(self):
                super().__init__()
                self.crnn = crnn

            def forward(self, x):
                return self.crnn.proj(self.crnn.conv(x).permute(0, 3, 1, 2).flatten(2)).permute(0, 2, 1)

        self.strips = go(Half().eval(), 'number-strips', torch.rand(60, 1, 48, 384), {0: 'batch'})
        self.finish = None
        if finish:
            import timm
            net = timm.create_model(finish[0], pretrained=False, num_classes=6)
            net.load_state_dict(torch.load(finish[1], map_location='cpu', weights_only=True))
            self.finish = go(net.eval(), 'finish', torch.rand(1, 3, 320, 224), {0: 'batch'})
        norm = lambda s: (torch.tensor(s['mean']).view(1, 3, 1, 1), torch.tensor(s['std']).view(1, 3, 1, 1))
        self.norm, self.pick_norm = norm(spec), norm(pick)

    def answer(self, op, shape, data):
        t = self.torch
        if op == 'cells':
            w, h = shape
            x = t.from_numpy(np.frombuffer(data, np.uint8).reshape(h, w, 3).copy()).permute(2, 0, 1)[None].float() / 255
            return self.export(*self.detector(x))[0].numpy()
        x = t.from_numpy(np.frombuffer(data, '<f4').copy())
        if op == 'fingerprints':
            return self.matcher((x.view(-1, 3, 224, 224) - self.norm[0]) / self.norm[1]).numpy()
        if op == 'print':
            return self.picker((x.view(1, 3, 448, 320) - self.pick_norm[0]) / self.pick_norm[1]).numpy()
        if op == 'finish':
            return np.zeros(0) if self.finish is None else self.finish((x.view(1, 3, 320, 224) - self.norm[0]) / self.norm[1]).numpy()
        if op == 'strips':
            return np.concatenate([self.strips(b).numpy() for b in x.view(-1, 1, 48, 384).split(60)])
        if op == 'characters':
            return np.concatenate([self.reader(b).numpy() for b in x.view(-1, 1, 48, 384).split(60)])
        return self.language.run(None, {'image': ((x.view(1, 3, 336, 448) - self.norm[0]) / self.norm[1]).numpy()})[0]


class Runner:
    def __init__(self, runner, pack, models):
        self.p, self.models = subprocess.Popen([str(runner.resolve()), str(pack.resolve())], stdin=subprocess.PIPE, stdout=subprocess.PIPE), models

    def scan(self, rgb):
        h, w = rgb.shape[:2]
        self.p.stdin.write(f'{w} {h}\n'.encode() + rgb.tobytes()); self.p.stdin.flush()
        while True:
            line = self.p.stdout.readline().decode()
            if not line:
                raise SystemExit('the runner stopped')
            op, _, rest = line.strip().partition(' ')
            if op == 'result':
                return json.loads(rest)
            shape = [int(v) for v in rest.split()]
            data = self.p.stdout.read(shape[0] * shape[1] * 3 if op == 'cells' else shape[0] * 4)
            out = np.ascontiguousarray(self.models.answer(op, shape, data), dtype='<f4').tobytes()
            self.p.stdin.write(struct.pack('<Q', len(out)) + out); self.p.stdin.flush()


def load(path, longest=3000):
    from PIL import Image, ImageOps
    img = ImageOps.exif_transpose(Image.open(path)).convert('RGB')
    if max(img.size) > longest:
        k = longest / max(img.size)
        img = img.resize((round(img.width * k), round(img.height * k)), Image.LANCZOS)
    return np.asarray(img)


def area(q):
    x, y = np.asarray(q).T
    return abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1))) / 2


def labelled(cards, guide, w, h):
    if not cards:
        return None
    if guide:
        c = np.array([(guide[0] + guide[2]) / 2 * w, (guide[1] + guide[3]) / 2 * h])
        return min(cards, key=lambda k: np.hypot(*(np.mean(k['quad'], 0) - c)))
    return max(cards, key=lambda k: area(k['quad']))


def report(rows):
    groups = collections.defaultdict(list)
    for r in rows:
        groups[r['group']].append(r); groups['ALL'].append(r)
    for g, v in sorted(groups.items()):
        n, c = len(v), [r for r in v if r['card'] and r['card']['candidates']]
        first = sum(r['card']['candidates'][0]['print'] == r['truth'] for r in c)
        five = sum(r['truth'] in [k['print'] for k in r['card']['candidates']] for r in c)
        sure = [r for r in c if r['card']['settled']]
        wrong = sum(r['card']['candidates'][0]['print'] != r['truth'] for r in sure)
        print(f"{g:22} {n:5} photos | first answer right {first / n:6.1%} | among five {five / n:6.1%} | sure {len(sure) / n:6.1%}, of those wrong {wrong} ({wrong / max(1, len(sure)):.1%})")


def report_finishes(rows, catalog):
    """The version is picked as the app does (ScanVersion.swift): the likeliest of the card's own, asked for below 0.80."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / 'pipeline'))
    from build_scanner import FINISHES
    kind = {f: n for n, group in enumerate(FINISHES) for f in group}
    db = sqlite3.connect(f'file:{catalog}?mode=ro', uri=True)
    counts = collections.defaultdict(collections.Counter)
    for r in rows:
        if not r.get('finish') or not r['card'] or not r['card']['finish']:
            continue
        kinds = sorted({kind[f] for f, in db.execute('SELECT finish FROM variants WHERE card_id=?', (r['truth'],)) if f in kind})
        want = {'normal': 0, 'holo': 1, 'reverse': 2}[r['finish']]
        if want == 0 and 0 not in kinds:   # marked "no reverse", and the card is always a holo
            want = 1
        if len(kinds) < 2 or want not in kinds:
            continue
        p = np.exp([r['card']['finish'][k] for k in kinds]); p /= p.sum()
        right, sure = int(kinds[int(p.argmax())] == want), int(p.max() >= 0.80)
        for group in (r['finish'], 'all finishes'):
            counts[group].update(photos=1, right=right, sure=sure, sure_right=sure * right)
    for group, c in sorted(counts.items(), key=lambda x: x[1]['photos']):
        print(f"{group:14s} {c['photos']:5d}  right {c['right'] / c['photos']:.1%}  not asked {c['sure'] / c['photos']:.1%}, of those right {c['sure_right'] / max(1, c['sure']):.1%}")


def main():
    ap = argparse.ArgumentParser()
    for k in ('runner', 'pack', 'code', 'weights', 'photos', 'out'):
        ap.add_argument('--' + k, required=True, type=pathlib.Path)
    ap.add_argument('--shard', default='0/1'); ap.add_argument('--limit', type=int); ap.add_argument('--threads', type=int, default=1)
    ap.add_argument('--finish', nargs=2, metavar=('ARCH', 'WEIGHTS')); ap.add_argument('--catalog', type=pathlib.Path)
    a = ap.parse_args()
    k, n = map(int, a.shard.split('/'))
    photos = json.loads(a.photos.read_text())[k::n][:a.limit]
    key = lambda p: (p['file'], str(p.get('guide')))   # a photo of a page is listed once for every card in it
    done = {key(r): r for r in map(json.loads, a.out.open())} if a.out.exists() else {}
    runner = Runner(a.runner, a.pack, Models(a.weights, a.code, a.threads, a.finish))
    with a.out.open('a') as f:
        last = None
        for p in photos:
            if key(p) in done:
                continue
            t = time.time()
            if last != p['file']:
                last, rgb = p['file'], load(p['file'])
                r = runner.scan(rgb)
            row = {**p, 'cards': len(r['cards']), 'sec': round(time.time() - t, 2), 'card': labelled(r['cards'], p.get('guide'), rgb.shape[1], rgb.shape[0])}
            f.write(json.dumps(row) + '\n'); f.flush()
            done[key(p)] = row
    rows = [done[key(p)] for p in photos]
    report(rows)
    if a.catalog:
        report_finishes(rows, a.catalog)


if __name__ == '__main__':
    sys.exit(main())
