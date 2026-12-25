#!/usr/bin/env python3
"""Temporary: which form of the card finder (detector) runs on this Mac, and on which chip.

    python detector.py make <folder> <scanner code> <weights>   the model in several forms, and what PyTorch says
    python detector.py try <folder> <program>                   each form, chip, size and hint in a process of its own
"""
import json, pathlib, subprocess, sys, warnings
import numpy as np

SIZES = [(960, 1280), (1280, 960), (1280, 1280)]


def picture(w, h): return (np.arange(w * h * 3) % 251).astype(np.uint8).reshape(h, w, 3)


def make(out, code, weights):
    warnings.filterwarnings('ignore')
    sys.path.insert(0, code)
    import coremltools as ct, torch
    from cardcorpus_scanner import detector, tower
    from cardcorpus_scanner.scanner import load_config
    F, cfg = torch.nn.functional, load_config(pathlib.Path(weights))
    net = detector.build(cfg['detector']['model'])
    net.load_state_dict(tower.state_dict(pathlib.Path(weights) / 'models/detector.safetensors'))
    net.eval()

    class Form(torch.nn.Module):
        def __init__(self):
            super().__init__()
            self.net = net
    class Whole(Form):   # as in the pack
        def forward(self, x): return detector.export_tensor(*self.net(x))
    class Plain(Form):   # without the step that keeps only the peaks
        def forward(self, x):
            heat, reg, corner = self.net(x)
            return torch.cat([torch.sigmoid(heat), reg, torch.sigmoid(corner[:, :1]), corner[:, 1:]], 1)
    class Compared(Form):   # the peaks found by >= instead of ==
        def forward(self, x):
            heat, reg, corner = self.net(x)
            keep = lambda s: s * (s >= F.max_pool2d(s, 3, 1, 1)).to(s.dtype)
            return torch.cat([keep(torch.sigmoid(heat)), reg, keep(torch.sigmoid(corner[:, :1])), corner[:, 1:]], 1)
    class Backbone(Form):   # the first half alone
        def forward(self, x): return self.net.backbone(x)[-1]

    some = lambda: ct.EnumeratedShapes(shapes=[[1, 3, h, w] for w, h in SIZES], default=[1, 3, 1280, 960])
    f16, f32, v17, v18 = ct.precision.FLOAT16, ct.precision.FLOAT32, ct.target.iOS17, ct.target.iOS18
    forms = {'shipped': (Whole, some(), f16, v17), 'fixed': (Whole, (1, 3, 1280, 960), f16, v17), 'bits32': (Whole, some(), f32, v17),
             'ios18': (Whole, some(), f16, v18), 'plain': (Plain, some(), f16, v17), 'compared': (Compared, some(), f16, v17),
             'backbone': (Backbone, some(), f16, v17), 'tensor': (Whole, some(), f16, v17)}
    said = {}
    for name, (kind, shape, precision, target) in forms.items():
        m = kind().eval()
        with torch.no_grad():
            traced = torch.jit.trace(m, torch.rand(1, 3, 1280, 960), check_trace=False)
            for w, h in SIZES:
                a = m(torch.from_numpy(picture(w, h).transpose(2, 0, 1)[None].copy()).float() / 255).double().numpy().reshape(-1)
                every = max(1, a.size // 2000)
                said[f'{name} {w}x{h}'] = {'count': int(a.size), 'every': every, 'values': a[::every].round(5).tolist()}
        given = (ct.TensorType(name='image', shape=shape, dtype=np.float32) if name == 'tensor' else
                 ct.ImageType(name='image', shape=shape, scale=1 / 255., color_layout=ct.colorlayout.RGB))
        ml = ct.convert(traced, inputs=[given], outputs=[ct.TensorType(name='cells', dtype=np.float32)], convert_to='mlprogram',
                        minimum_deployment_target=target, compute_precision=precision, skip_model_load=True)
        ml.save(str(out / f'{name}.mlpackage'))
        print('PROBE made', name, flush=True)
    (out / 'said.json').write_text(json.dumps(said))


def attempt(out, program):
    import platform
    said, arm = json.loads((out / 'said.json').read_text()), platform.machine() == 'arm64'
    units = ['cpu', 'gpu', 'neural', 'all'] if arm else ['cpu']
    runs = [('shipped', u, s, 'none') for u in units for s in SIZES] + [('shipped', u, SIZES[0], h) for u in units for h in ('frequent', 'infrequent', 'fast')]
    runs += [(f, u, SIZES[0], 'none') for f in ('fixed', 'bits32', 'ios18', 'plain', 'compared', 'backbone', 'tensor') for u in units]
    runs += [(f, 'cpu', s, 'none') for f in ('bits32', 'plain', 'compared', 'tensor') for s in SIZES[1:]]
    for form, unit, (w, h), hint in runs:
        what = f'{form} {unit} {w}x{h} {hint}'
        try:
            r = subprocess.run([program, str(out / f'{form}.mlpackage'), unit, str(w), str(h), hint], capture_output=True, timeout=120)
        except subprocess.TimeoutExpired:
            print('PROBE', what, '-> over 120 s', flush=True)
            continue
        got = np.frombuffer(r.stdout, '<f4')
        want = said[f'{form} {w}x{h}']
        notes = ' | '.join(r.stderr.decode(errors='replace').strip().splitlines()[-3:])[:300]
        if r.returncode or got.size != want['count']:
            print('PROBE', what, f'-> ended with {r.returncode}, {got.size} numbers of {want["count"]}: {notes}', flush=True)
        else:
            a = got[::want['every']].astype(np.float64)
            print('PROBE', what, f'-> alike {np.corrcoef(a, want["values"])[0, 1]:.5f}, largest difference {np.abs(a - want["values"]).max():.3f}; {notes}', flush=True)


if __name__ == '__main__':
    folder = pathlib.Path(sys.argv[2])
    folder.mkdir(parents=True, exist_ok=True)
    make(folder, *sys.argv[3:5]) if sys.argv[1] == 'make' else attempt(folder, sys.argv[3])
