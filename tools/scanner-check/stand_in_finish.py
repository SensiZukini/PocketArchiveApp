#!/usr/bin/env python3
"""A stand-in for the finish model, to check its way into the app where the real weights may not go (CI).

Writes weights.pt, the same network with its public ImageNet weights and a made-up last layer, for build_scanner.py
--finish, and finish-check.json, what PyTorch answers to a made-up picture. ScannerModelsTests compares Core ML with it.

    python tools/scanner-check/stand_in_finish.py <folder>
"""
import json, pathlib, sys

import timm, torch

ARCH = 'resnet10t'
out = pathlib.Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
torch.manual_seed(1)
net = timm.create_model(ARCH, pretrained=True, num_classes=6).eval()
torch.nn.init.normal_(net.fc.weight, std=0.5)
torch.save(net.state_dict(), out / 'weights.pt')
x = (torch.arange(3 * 320 * 224) % 251 / 250).float().view(1, 3, 320, 224)   # the test makes the same one
mean, std = (torch.tensor(v).view(1, 3, 1, 1) for v in ([0.485, 0.456, 0.406], [0.229, 0.224, 0.225]))
with torch.no_grad():
    answer = net((x - mean) / std)[0].tolist()
(out / 'finish-check.json').write_text(json.dumps(answer))
print('SCANNER_FINISH expected', [round(v, 3) for v in answer])
