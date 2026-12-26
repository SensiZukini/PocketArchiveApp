#!/usr/bin/env python3
"""What every scanner model should answer inside the app, for ScannerModelsTests (CI).

    python tools/scanner-check/expected.py finish <folder>                          before build_scanner.py
    python tools/scanner-check/expected.py answers <folder> <weights> <scanner code>  after it

finish writes weights.pt, a stand-in for the finish model where the real weights may not go: the same network with its
public ImageNet weights and a made-up last layer, for build_scanner.py --finish. answers writes answers.json, what
PyTorch says to a made-up picture for each model: [how many numbers there are, every how many one is kept, those].
"""
import json, pathlib, sys

import numpy as np

ARCH = 'resnet10t'


def stand_in(out):
    import timm, torch
    torch.manual_seed(1)
    net = timm.create_model(ARCH, pretrained=True, num_classes=6).eval()
    torch.nn.init.normal_(net.fc.weight, std=0.5)
    torch.save(net.state_dict(), out / 'weights.pt')


def answers(out, weights, code):
    from check import Models
    models, said = Models(weights, code, 4, (ARCH, out / 'weights.pt')), {}
    numbers = lambda n: (np.arange(n) % 251 / 250).astype('<f4').tobytes()   # the test makes the same ones
    for name, op, shape, data in [
            ('detector', 'cells', (960, 1280), (np.arange(960 * 1280 * 3) % 251).astype(np.uint8).tobytes()),
            ('matcher', 'fingerprints', None, numbers(4 * 3 * 224 * 224)), ('picker', 'print', None, numbers(3 * 448 * 320)),
            ('number-reader', 'characters', None, numbers(180 * 48 * 384)), ('finish', 'finish', None, numbers(3 * 320 * 224)),
            ('language', 'language', None, numbers(3 * 336 * 448))]:
        a = np.asarray(models.answer(op, shape, data), dtype=np.float64).reshape(-1)
        every = max(1, a.size // 4000)
        said[name] = {'count': a.size, 'every': every, 'values': [round(v, 5) for v in a[::every].tolist()]}
        print('SCANNER_EXPECTED', name, a.size, [round(v, 3) for v in a[:4].tolist()], flush=True)
    (out / 'answers.json').write_text(json.dumps(said))


if __name__ == '__main__':
    what, folder = sys.argv[1], pathlib.Path(sys.argv[2])
    folder.mkdir(parents=True, exist_ok=True)
    stand_in(folder) if what == 'finish' else answers(folder, *sys.argv[3:5])
