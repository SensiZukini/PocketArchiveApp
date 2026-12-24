#!/usr/bin/env python3
"""Build the scanner part of a local asset pack from the CardCorpus scanner release on Hugging Face.

Writes into --out (never into the repo):
    detector, matcher, picker, number-reader, language .mlpackage   the release's five models as Core ML, 16-bit
    number-strips.mlpackage, number-layers.f32   the number reader again in two halves: its picture layers as Core ML,
                   and the weights of the rest, which the app works out itself, much faster (NumberLayers.swift)
    finish.mlpackage   which finish a card has, with --finish: weights trained by pipeline/train_finish.py
    index.f16      rows x 512 little-endian float16: a fingerprint of every English and Japanese reference picture
    index.u32      row -> line of prints.tsv
    picker.f16     rows x 512 float16, the print picker's gallery (English and Japanese prints)
    picker.u32     row -> line of prints.tsv
    prints.tsv     one line per card: id ("<set>/<card>", the catalog's id) and what the scanner weighs (PRINT_COLUMNS)
    heads.f32      card-back prototype (512), orientation head (256 x 513, then 4 x 257)
    stamp.f32      the 1st Edition stamp's templates, a size each, picture then mask (config.json lists them)
    config.json    release, sizes, settings of every stage
    LICENSE.md, NOTICE, LICENSE-DINOv3.md, LICENSE-Apache-2.0.txt
build_pack.py --scanner <out> adds them to the pack under scanner/. Every downloaded file is checked against the
release's SHA-256 (pinned below). The models' layers come from the scanner's own code (--code, a checkout of
github.com/cardcorpus/pokemon-card-scanner at CODE). Needs numpy, torch 2.7, timm, coremltools 9, onnx, onnxruntime
and opencv-python-headless; it runs on Linux and macOS.

    python pipeline/build_scanner.py --out ../PocketArchiveWork/scanner-pack --code ../pokemon-card-scanner \\
        [--catalog <catalog.sqlite>] [--snapshot <hf snapshot dir>]
"""
import argparse, collections, gzip, hashlib, json, pathlib, re, shutil, sqlite3, subprocess, sys, urllib.request, warnings

import numpy as np

REPO, REVISION, RELEASE = 'cardcorpus/pokemon-card-scanner', 'a8060e1fd3bea710c6fcf87d05f7830efafd91cd', '2026-12-23'
CODE = 'e30a65f3f28e8b11aa3baff370ce0ef3fe1da4ef'
SHA256 = {
    'LICENSE.md': 'df6d3d869c794834a469800d4bd5a7efc5f42190920aa9be85c4be7bacbeb68a',
    'NOTICE': '441c00aa4eefe826cef4cf2faaebca65134eb81fab9d59da6afbe901abbd1f15',
    'LICENSES/DINOv3-License.md': '25d122eb8f5b880fd23c736fb6ea8018ee45c12237e00b8a86d14c653904999e',
    'LICENSES/Apache-2.0.txt': 'c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4',
    'index/cards.jsonl.gz': '9ebd074fc81bc0fb5c8395fa1db892daecf6e61e5f5ea0aa1dcd5f6c098e1cfc',
    'index/dupe-groups.json': 'dd06bc0dea5a420edb2ecf4b989960becdcc58ff079b9b6147aa71fcf9725eec',
    'index/embeddings.npy': '6b178d333bd1d37f7cdb123425ffca7c4ba4e4cbc8137ef05dd594775e4d08ee',
    'index/picker-embeddings.npy': 'a15242b129d8108263bce08467fa4636a9646d6beb500b12144ecc8b8140f848',
    'index/picker-rows.json': '1c2b2b5ce65589f75db052118cf830205bfcb4f9136782d4b5f04005f2d8bf16',
    'index/rows.json': '796658b507288e84f139f13180d344b25cfc8088710078fb0253346ca82e2553',
    'models/detector.safetensors': '68c9e9ead66dd2ad29f25cd7dfd81f58c71c3ec1939eac1b1151018afba807b9',
    'models/heads.safetensors': 'eb4d01472685e71d4f84bc33dab19a2dad15d1c7efc04502d9b905f68faec877',
    'models/language-classifier.onnx': '9c901261f4c42eaa1376c35d0c64afa7bbf43d91b4497f551ae30775c7062e0e',
    'models/matcher.safetensors': 'f7a8f7ae39647f4174e850ecf0ea4cf777c6f4987103ef26002749dc4249b721',
    'models/number-reader.json': 'a9ba3cd976c02529b8685a1ac060e7b9042f0382ae4a2f2deb2f43873fb2f3ee',
    'models/number-reader.safetensors': 'b044da4a333736a1a6734a6794aee7a230dd77f739be9a756b03a7effb359a25',
    'models/picker.safetensors': '1a65e6c1d66a66bdb29292e61ff0c63b0299ad1e87c490a3fd7f1b27f32a5ff9',
    'pipeline.json': '4389c1ef621c7c2008ea2bea3b7be33ad9b692dad915dfaa4949a6463c6132f8',
}
CATALOGS = {'english', 'japanese'}
PRINT_COLUMNS = ['id', 'same_name', 'number', 'language', 'release', 'artwork', 'same_card', 'released', 'prior', 'picker_group', 'original']
# Where a 1st Edition stamp can sit, in a card of 600 x 825 (upstream marks.py): x0, x1, y0, y1 and the template's sizes.
STAMP_REGIONS = ((0, 110, 355, 510, (0.9, 1.0, 1.1)), (60, 180, 700, 800, (0.6, 0.7, 0.8, 0.9)),
                 (450, 595, 15, 125, (0.6, 0.7, 0.8, 0.9, 1.0)))
STRIPS = 180   # number strips per card: 6 places x 5 x 3 offsets x 2 scales
# The finish model's answers, in order (CardFinish.Kind in the app), and the catalog's finishes each stands for.
FINISHES = (('non_holo',), ('holo', 'cosmos_holo', 'pixel_cosmos_holo', 'cracked_ice_holo', 'mirror_holo', 'tinsel_holo', 'crosshatch_holo', 'confetti_holo', 'mirage_holo'),
            ('reverse_holo', 'reverse_cosmos_holo'), ('poke_ball',), ('master_ball',),
            ('energy_symbol', 'dusk_ball', 'love_ball', 'friend_ball', 'quick_ball', 'team_rocket_logo_mirror_holo'))
FINISH_SIZE = (320, 224)


def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def fetch(name, snapshot, cache):
    p = (snapshot / name) if snapshot else (cache / name)
    if not p.exists():
        p.parent.mkdir(parents=True, exist_ok=True)
        url = f'https://huggingface.co/{REPO}/resolve/{REVISION}/{name}'
        print('download', url, flush=True)
        req = urllib.request.Request(url, headers={'User-Agent': 'pocket-archive-build-scanner/2.0'})
        with urllib.request.urlopen(req) as r, open(p.with_suffix(p.suffix + '.part'), 'wb') as f:
            shutil.copyfileobj(r, f, 1 << 20)
        p.with_suffix(p.suffix + '.part').replace(p)
    if sha256(p) != SHA256[name]:
        raise SystemExit(f'{name}: checksum does not match the pinned release')
    return p


# ---- index -------------------------------------------------------------------------------------------------------

def shared_name(name):
    """The name every printing of a card carries: no bracketed note, accents, capitals or apostrophes (upstream)."""
    import unicodedata
    base = (name or '').split(' (')[0]
    folded = ''.join(ch for ch in unicodedata.normalize('NFD', base) if unicodedata.category(ch) != 'Mn')
    return folded.casefold().replace("'", '').replace('\u2019', '')


def rows_and_cards(get, keep_print):
    """[(row, print)] for index rows whose card (or, for a print-less second view, its picture group's first card with
    a print, as upstream's Scanner does) is in an English or Japanese catalog; and each such print's own card line."""
    handles = json.loads(get('index/rows.json').read_text())
    groups = json.loads(get('index/dupe-groups.json').read_text())
    cards = {}
    with gzip.open(get('index/cards.jsonl.gz'), 'rt', encoding='utf-8') as f:
        for line in f:
            r = json.loads(line)
            r['print'] = r.get('print') or (f"{r['set']}/{r['card']}" if r.get('set') and r.get('card') else None)
            cards[r['handle']] = r
    first = {}
    for h, r in cards.items():
        g = groups.get(h)
        if g and r['print']:
            first.setdefault(g, h)
    rows, prints = [], {}
    for i, h in enumerate(handles):
        r = cards.get(h) or {}
        if not r.get('print'):
            r = cards.get(first.get(groups.get(h, ''), ''), {})
        if r.get('print') and r.get('catalog') in CATALOGS and keep_print(r['print']):
            rows.append((i, r['print']))
            if r['print'] not in prints or (r['kind'] == 'card' and prints[r['print']]['kind'] != 'card'):
                prints[r['print']] = r
    return rows, prints


def originals(prints):
    """{print: the print it repeats}: reprints that keep the original's name and collector number (EX Battle Stadium's
    72/109 is Ruby & Sapphire's 72/109), which nothing printed on the card tells apart. The original is the one from the
    set whose cards are out of that total; the earliest of several."""
    number = lambda r: (lambda t: t if re.fullmatch(r'\d{1,3}/\d{1,3}', t) else None)(re.sub(r'\s+', '', r.get('number') or ''))
    totals, same = collections.defaultdict(collections.Counter), collections.defaultdict(list)
    for p, r in prints.items():
        n = number(r)
        if n:
            totals[r['set']][int(n.split('/')[1])] += 1
            same[(shared_name(r.get('name')), n, r.get('language'))].append(p)
    out = {}
    for (_, n, _), group in same.items():
        if len(group) > 1:
            total = int(n.split('/')[1])
            home = [p for p in group if totals[prints[p]['set']].most_common(1)[0][0] == total] or group
            first = min(home, key=lambda p: prints[p].get('release_date') or '9999')
            out.update({p: first for p in group if p != first})
    return out


def write_index(get, out, keep):
    rows, prints = rows_and_cards(get, keep)
    order = {p: n for n, p in enumerate(prints)}

    def gallery(name, kept, file):
        emb = np.load(get(name), mmap_mode='r')
        sub = np.asarray(emb[np.array([i for i, _ in kept])], dtype='<f2')
        if not np.allclose(np.linalg.norm(sub.astype(np.float32), axis=1), 1.0, atol=2e-3):
            raise SystemExit(f'{name}: rows are not unit length')
        sub.tofile(out / f'{file}.f16')
        np.array([order[p] for _, p in kept], dtype='<u4').tofile(out / f'{file}.u32')

    gallery('index/embeddings.npy', rows, 'index')
    picker = json.loads(get('index/picker-rows.json').read_text())
    shown = [(i, m['print']) for i, m in enumerate(picker) if m['print'] in order]
    gallery('index/picker-embeddings.npy', shown, 'picker')
    group = {m['print']: m['group'] for m in picker}
    original, lines = originals(prints), []
    for p, r in prints.items():
        v = [p, shared_name(r.get('name')), r.get('number'), r.get('language'), r.get('release'), r.get('artwork_group'),
             r.get('same_card'), r.get('release_date'), r.get('scan_prior'), group.get(p), original.get(p)]
        lines.append('\t'.join('' if x is None else str(x).replace('\t', ' ').replace('\n', ' ') for x in v))
    (out / 'prints.tsv').write_bytes('\n'.join(lines).encode('utf-8'))   # LF on every OS: the app splits on \n
    return len(rows), len(prints), len(shown)


# ---- models ------------------------------------------------------------------------------------------------------

def attention_from_zero(limit):
    """Upstream's clamped_attention for the matcher and the picker, with every row's largest number taken off before the
    softmax. That leaves the softmax as it is, and what is then below -256 counts nothing either way. Without it, Core ML
    on an Apple chip's processor (macOS 15) answers softmax over 16-bit numbers up to 64,000 with "not a number"."""
    import contextlib, math
    import torch.nn.functional as F

    def attention(q, k, v, attn_mask=None, dropout_p=0.0, is_causal=False, scale=None, enable_gqa=False):
        assert attn_mask is None and not is_causal and dropout_p == 0.0
        s = scale if scale is not None else 1 / math.sqrt(q.shape[-1])
        x = ((q * (s / 16)) @ (k / 16).transpose(-2, -1)).clamp(-limit / 256, limit / 256)
        return ((x - x.amax(-1, keepdim=True)).clamp(min=-1.0) * 256).softmax(dim=-1) @ v

    @contextlib.contextmanager
    def use():
        original, F.scaled_dot_product_attention = F.scaled_dot_product_attention, attention
        try:
            yield
        finally:
            F.scaled_dot_product_attention = original
    return use()


def convert_models(get, out, code, finish):
    warnings.filterwarnings('ignore')
    sys.path.insert(0, str(code))
    import coremltools as ct, onnx, onnxruntime, torch
    from onnx import numpy_helper
    from cardcorpus_scanner import detector, number_reader, tower
    from cardcorpus_scanner.scanner import load_config
    cfg = load_config(get('pipeline.json').parent)
    tower.clamped_attention = attention_from_zero
    F = torch.nn.functional

    class Normalised(torch.nn.Module):
        """Pictures in 0...1 in; the model's mean and spread are part of it."""
        def __init__(self, model, spec):
            super().__init__()
            self.model = model
            self.register_buffer('mean', torch.tensor(spec['mean']).view(1, 3, 1, 1))
            self.register_buffer('std', torch.tensor(spec['std']).view(1, 3, 1, 1))

        def forward(self, x):
            return self.model((x - self.mean) / self.std)

    class Cells(torch.nn.Module):
        def __init__(self, model):
            super().__init__()
            self.model = model

        def forward(self, x):
            return detector.export_tensor(*self.model(x))

    class Strips(torch.nn.Module):
        """The number reader with its shapes written out: the converter can't follow them through f.shape."""
        def __init__(self, model):
            super().__init__()
            self.model = model

        def forward(self, x):
            f = self.model.conv(x).permute(0, 3, 1, 2).flatten(2)
            f, _ = self.model.rnn(self.model.proj(f))
            return self.model.head(f)

    class StripPictures(torch.nn.Module):
        """The number reader's first half, its last step written as a convolution: strips -> 192 numbers per frame."""
        def __init__(self, model):
            super().__init__()
            w = model.proj.weight.detach()   # 192 x (128 channels x 3 rows)
            self.conv, self.proj = model.conv, torch.nn.Conv2d(w.shape[1] // 3, w.shape[0], (3, 1))
            self.proj.weight.data = w.view(w.shape[0], -1, 3, 1).clone()
            self.proj.bias.data = model.proj.bias.detach().clone()

        def forward(self, x):
            return self.proj(self.conv(x))

    class Graph(torch.nn.Module):
        """The language model's ONNX graph run with PyTorch's operators, so the same converter can take it."""
        def __init__(self, path):
            super().__init__()
            g = onnx.load(str(path)).graph
            self.values = {i.name: torch.from_numpy(numpy_helper.to_array(i).copy()) for i in g.initializer}
            self.nodes, self.input, self.output = [], g.input[0].name, g.output[0].name
            for n in g.node:
                a = {x.name: onnx.helper.get_attribute_value(x) for x in n.attribute}
                if n.op_type == 'Constant':
                    self.values[n.output[0]] = torch.from_numpy(numpy_helper.to_array(a['value']).copy())
                else:
                    self.nodes.append((n.op_type, [i for i in n.input if i], n.output[0], a))

        def forward(self, x):
            v = {**self.values, self.input: x}
            for op, ins, name, a in self.nodes:
                t = [v[i] for i in ins]
                if op == 'Conv':
                    p = a.get('pads', [0] * 4)
                    v[name] = F.conv2d(t[0], t[1], t[2] if len(t) > 2 else None, tuple(a.get('strides', [1, 1])), (p[0], p[1]), 1, a.get('group', 1))
                elif op == 'Gemm':
                    v[name] = F.linear(t[0], t[1], t[2])
                elif op == 'ReduceMean':
                    v[name] = t[0].mean(tuple(a.get('axes') or [int(k) for k in t[1].reshape(-1)]), keepdim=bool(a.get('keepdims', 1)))
                elif op == 'Unsqueeze':
                    v[name] = t[0].unsqueeze(int(t[1].reshape(-1)[0]))
                else:
                    v[name] = {'HardSwish': lambda: F.hardswish(t[0]), 'HardSigmoid': lambda: F.hardsigmoid(t[0]), 'Relu': lambda: F.relu(t[0]),
                               'Mul': lambda: t[0] * t[1], 'Flatten': lambda: t[0].flatten(a.get('axis', 1)), 'Concat': lambda: torch.cat(t, a['axis']),
                               'GlobalAveragePool': lambda: t[0].mean((2, 3), keepdim=True)}[op]()
            return v[self.output]

    def save(model, name, given, gives, example, precision=ct.precision.FLOAT16):
        model = model.eval()
        with torch.no_grad():
            traced = torch.jit.trace(model, example, check_trace=False)
        ml = ct.convert(traced, inputs=[given], outputs=[ct.TensorType(name=gives, dtype=np.float32)], convert_to='mlprogram',
                        minimum_deployment_target=ct.target.iOS17, compute_precision=precision, skip_model_load=True)
        ml.author = 'CardCorpus (cardcorpus/pokemon-card-scanner), converted for Pocket Archive'
        p = out / f'{name}.mlpackage'
        shutil.rmtree(p, ignore_errors=True)
        ml.save(str(p))
        weights = next(p.rglob('weight.bin'))
        print(f'{name}: {weights.stat().st_size / 1e6:.1f} MB, weights {sha256(weights)[:16]}', flush=True)

    tensor = lambda name, *shape: ct.TensorType(name=name, shape=shape, dtype=np.float32)
    m = detector.build(cfg['detector']['model'])
    m.load_state_dict(tower.state_dict(get('models/detector.safetensors')))
    shapes = ct.EnumeratedShapes(shapes=[[1, 3, h, w] for w, h in detector.CANVASES], default=[1, 3, 1280, 960])
    save(Cells(m.eval()), 'detector', ct.ImageType(name='image', shape=shapes, scale=1 / 255., color_layout=ct.colorlayout.RGB), 'cells', torch.rand(1, 3, 1280, 960))
    spec = cfg['embedder']
    save(Normalised(tower.load(get('models/matcher.safetensors'), spec), spec), 'matcher', tensor('cards', 4, 3, 224, 224), 'fingerprints', torch.rand(4, 3, 224, 224))
    spec = {**cfg['embedder'], **cfg['picker']['backbone'], 'size': list(cfg['picker']['size'])}
    save(Normalised(tower.load(get('models/picker.safetensors'), spec), spec), 'picker', tensor('card', 1, 3, *spec['size']), 'fingerprint', torch.rand(1, 3, *spec['size']))
    settings = json.loads(get('models/number-reader.json').read_text())
    m = number_reader.build(settings['charset'])
    m.load_state_dict(tower.state_dict(get('models/number-reader.safetensors')))
    save(Strips(m.eval()), 'number-reader', tensor('strips', STRIPS, 1, *settings['strip']), 'logits', torch.rand(STRIPS, 1, *settings['strip']))
    m = number_reader.build(settings['charset'])
    m.load_state_dict(tower.state_dict(get('models/number-reader.safetensors')))
    half, x = StripPictures(m.eval()).eval(), torch.rand(2, 1, *settings['strip'])
    with torch.no_grad():
        if (m.head(m.rnn(half(x)[:, :, 0].permute(0, 2, 1))[0]) - m(x)).abs().max() > 1e-3:
            raise SystemExit("the number reader's two halves do not make up the whole")
    save(half, 'number-strips', tensor('strips', STRIPS // 3, 1, *settings['strip']), 'features', torch.rand(STRIPS // 3, 1, *settings['strip']))
    way = lambda name, layer, back: getattr(m.rnn, f'{name}_l{layer}{"_reverse" if back else ""}').detach()
    parts = []
    for layer in range(m.rnn.num_layers):
        for back in (False, True):
            parts += [way('weight_ih', layer, back).T, way('weight_hh', layer, back).T, way('bias_ih', layer, back) + way('bias_hh', layer, back)]
    np.concatenate([p.contiguous().numpy().astype('<f4').reshape(-1) for p in parts + [m.head.weight.detach().T, m.head.bias.detach()]]).tofile(out / 'number-layers.f32')
    if finish:
        import timm
        arch, weights = finish
        m = timm.create_model(arch, pretrained=False, num_classes=len(FINISHES))
        m.load_state_dict(torch.load(weights, map_location='cpu', weights_only=True))
        spec = {'mean': [0.485, 0.456, 0.406], 'std': [0.229, 0.224, 0.225]}
        save(Normalised(m, spec), 'finish', tensor('card', 1, 3, *FINISH_SIZE), 'logits', torch.rand(1, 3, *FINISH_SIZE))
    graph, x = Graph(get('models/language-classifier.onnx')), torch.randn(1, 3, 336, 448)
    want = onnxruntime.InferenceSession(str(get('models/language-classifier.onnx')), providers=['CPUExecutionProvider']).run(None, {'image': x.numpy()})[0]
    if np.abs(graph(x).numpy() - want).max() > 1e-3:
        raise SystemExit('the language model does not match its ONNX file')
    # In 32 bits: small enough, closer to the original, and Core ML on an Intel Mac (macOS 15) can't run it in 16.
    save(Normalised(graph, cfg['embedder']), 'language', tensor('card', 1, 3, 336, 448), 'logits', torch.rand(1, 3, 336, 448), ct.precision.FLOAT32)


def write_heads(get, out, code):
    """The two small heads and the 1st Edition stamp's templates, ready to use."""
    import cv2
    from safetensors.numpy import load_file
    heads = load_file(str(get('models/heads.safetensors')))
    parts = [heads['back_prototype'], heads['orient_hidden'], heads['orient_probe']]
    if [p.shape for p in parts] != [(512,), (256, 513), (4, 257)]:
        raise SystemExit('heads.safetensors: unexpected shapes')
    np.concatenate([p.astype('<f4').reshape(-1) for p in parts]).tofile(out / 'heads.f32')
    tpl = cv2.imread(str(code / 'cardcorpus_scanner' / 'edition-stamp.png'), cv2.IMREAD_GRAYSCALE).astype(np.float32)
    mask = cv2.dilate((tpl < 110).astype(np.uint8), np.ones((5, 5), np.uint8)).astype(np.float32)
    stamps, data = [], []
    for x0, x1, y0, y1, scales in STAMP_REGIONS:
        for s in scales:
            w, h = int(round(tpl.shape[1] * s)), int(round(tpl.shape[0] * s))
            stamps.append({'x0': x0, 'x1': x1, 'y0': y0, 'y1': y1, 'w': w, 'h': h})
            data += [cv2.resize(tpl, (w, h), interpolation=cv2.INTER_AREA), cv2.resize(mask, (w, h), interpolation=cv2.INTER_NEAREST)]
    np.concatenate([d.astype('<f4').reshape(-1) for d in data]).tofile(out / 'stamp.f32')
    return stamps


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--code', required=True, type=pathlib.Path, help='a checkout of github.com/cardcorpus/pokemon-card-scanner')
    ap.add_argument('--catalog', type=pathlib.Path, help='keep only rows whose card is in this catalog.sqlite')
    ap.add_argument('--snapshot', type=pathlib.Path, help='a local Hugging Face snapshot of the release')
    ap.add_argument('--cache', type=pathlib.Path, help='download folder (default: <out>/../scanner-download)')
    ap.add_argument('--finish', nargs=2, metavar=('ARCH', 'WEIGHTS'), help='the finish model: its timm architecture and trained weights')
    ap.add_argument('--no-models', action='store_true', help='leave the Core ML models as they are')
    a = ap.parse_args()
    head = subprocess.run(['git', '-C', str(a.code), 'rev-parse', 'HEAD'], capture_output=True, text=True).stdout.strip()
    if head != CODE:
        raise SystemExit(f'{a.code} is at {head or "no commit"}, not the pinned {CODE}')
    cache = a.cache or a.out.parent / 'scanner-download'
    get = lambda n: fetch(n, a.snapshot, cache)
    keep = lambda p: True
    if a.catalog:
        db = sqlite3.connect(f'file:{a.catalog}?mode=ro', uri=True)
        keep = {r[0] for r in db.execute('SELECT id FROM cards')}.__contains__
        db.close()
    a.out.mkdir(parents=True, exist_ok=True)
    rows, prints, picker = write_index(get, a.out, keep)
    stamps = write_heads(get, a.out, a.code)
    if not a.no_models:
        convert_models(get, a.out, a.code, a.finish)
    for src, dst in (('LICENSE.md', 'LICENSE.md'), ('NOTICE', 'NOTICE'), ('LICENSES/DINOv3-License.md', 'LICENSE-DINOv3.md'),
                     ('LICENSES/Apache-2.0.txt', 'LICENSE-Apache-2.0.txt')):
        shutil.copyfile(get(src), a.out / dst)
    # What the app keeps its compiled copies of the models under.
    models = {m.stem: hashlib.sha256((m / 'Data/com.apple.CoreML/weights/weight.bin').read_bytes() + (m / 'Data/com.apple.CoreML/model.mlmodel').read_bytes()).hexdigest()[:16]
              for m in sorted(a.out.glob('*.mlpackage'))}
    reader = json.loads(get('models/number-reader.json').read_text())
    p = json.loads(get('pipeline.json').read_text())
    config = {'format': 2, 'release': RELEASE, 'repo': REPO, 'revision': REVISION, 'models': models, 'rows': rows, 'prints': prints, 'picker_rows': picker,
              'charset': reader['charset'], 'slots': [{k: s[k] for k in ('cx', 'cy', 'w', 'h')} for s in reader['slots']],
              'denominators': reader['denominators'], 'stamps': stamps, 'fusion': p['fusion'], 'number': p['number'],
              'conf': p['detector']['conf'], 'contain': p['detector']['contain'], 'twin_gap': p['twin']['sim_gap'],
              'orientation': p['orientation'], 'rules': {k: v for k, v in p['rules'].items() if k in ('rescue_conf', 'rescue_sim', 'rescue_overlap', 'junk_conf', 'junk_sim', 'back_sim')}}
    (a.out / 'config.json').write_text(json.dumps(config, indent=1), encoding='utf-8')
    print(f'{rows} pictures of {prints} cards, {picker} for the print picker')


if __name__ == '__main__':
    sys.exit(main())
