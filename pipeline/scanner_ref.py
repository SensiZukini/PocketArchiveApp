#!/usr/bin/env python3
"""Reference implementation of the app's card scanner, in numpy only (no torch).

The Swift scanner (PocketArchive/Scanner/) computes exactly these steps; ScannerParityTests compare the two
on the same inputs. Steps, for one photo and the card's four corners:

  1. both portrait turns of the quad (the edge q0->q1 is a short edge), each warped to 384 x 536
     (projective, bilinear, black outside the photo)
  2. each crop resized to 224 x 312 with a triangle (bilinear antialias) filter, rows 44..267 kept
     (torchvision's Resize(224) + CenterCrop(224), as the matcher was trained), ImageNet mean/std
  3. the CardCorpus matcher (DINOv3 ViT-S/16 fine-tune) read straight from matcher.safetensors -> 512-d, unit length
  4. cosine against the pack's index (en/ja rows only); the turn whose best row is higher wins
  5. top 20 rows, one entry per print, at most 10 candidates

Upstream's number reader, print picker and SIFT verifier are not used: the app shows the candidates and the user
picks. Detection (the quad) comes from the caller: Vision in the app, the known quad in the synthetic tests.
"""
import json, math, struct
from pathlib import Path

import numpy as np

W, H = 384, 536            # upstream Scanner.W/H
RS_W, RS_H, CROP_TOP = 224, 312, 44
MEAN = np.array([0.485, 0.456, 0.406], np.float32)
STD = np.array([0.229, 0.224, 0.225], np.float32)
TOP_ROWS, MAX_CANDIDATES = 20, 10


def read_safetensors(path):
    raw = Path(path).read_bytes()
    n = struct.unpack('<Q', raw[:8])[0]
    head = json.loads(raw[8:8 + n])
    out = {}
    for k, v in head.items():
        if k == '__metadata__':
            continue
        dt = {'F32': np.float32, 'F16': np.float16}[v['dtype']]
        a, b = v['data_offsets']
        out[k] = np.frombuffer(raw[8 + n + a:8 + n + b], dt).reshape(v['shape']).astype(np.float32)
    return out


def homography(src, dst):
    """3x3 H with H @ (x, y, 1) ~ dst for the 4 src points (float64)."""
    a, b = [], []
    for (x, y), (u, v) in zip(src, dst):
        a.append([x, y, 1, 0, 0, 0, -u * x, -u * y]); b.append(u)
        a.append([0, 0, 0, x, y, 1, -v * x, -v * y]); b.append(v)
    h = np.linalg.solve(np.array(a, np.float64), np.array(b, np.float64))
    return np.append(h, 1.0).reshape(3, 3)


def warp(img, quad, w=W, h=H):
    """img (h, w, 3) uint8; quad 4x2 photo pixels, card order TL TR BR BL -> (h, w, 3) float32 in 0..255."""
    m = homography([(0, 0), (w, 0), (w, h), (0, h)], quad)
    v, u = np.mgrid[0:h, 0:w].astype(np.float64)
    u += 0.5; v += 0.5
    d = m[2, 0] * u + m[2, 1] * v + m[2, 2]
    x = (m[0, 0] * u + m[0, 1] * v + m[0, 2]) / d - 0.5
    y = (m[1, 0] * u + m[1, 1] * v + m[1, 2]) / d - 0.5
    x0 = np.floor(x).astype(np.int64); y0 = np.floor(y).astype(np.int64)
    fx = (x - x0).astype(np.float32)[..., None]; fy = (y - y0).astype(np.float32)[..., None]
    ih, iw = img.shape[:2]
    src = img.astype(np.float32)

    def tap(yy, xx):
        ok = (xx >= 0) & (xx < iw) & (yy >= 0) & (yy < ih)
        return np.where(ok[..., None], src[np.clip(yy, 0, ih - 1), np.clip(xx, 0, iw - 1)], 0.0)
    top = tap(y0, x0) * (1 - fx) + tap(y0, x0 + 1) * fx
    bot = tap(y0 + 1, x0) * (1 - fx) + tap(y0 + 1, x0 + 1) * fx
    return (top * (1 - fy) + bot * fy).astype(np.float32)


def aa_weights(n_in, n_out):
    """PIL's bilinear reduce: triangle filter of support `scale`, normalised. -> list of (start, weights)."""
    scale = n_in / n_out
    support = max(scale, 1.0)
    out = []
    for i in range(n_out):
        c = (i + 0.5) * scale
        lo = max(int(c - support + 0.5), 0); hi = min(int(c + support + 0.5), n_in)
        w = np.array([max(0.0, 1.0 - abs((x - c + 0.5) / support)) for x in range(lo, hi)], np.float64)
        out.append((lo, (w / w.sum()).astype(np.float32)))
    return out


def resize_aa(img, w, h):
    rows = np.stack([np.tensordot(wt, img[:, lo:lo + len(wt)], axes=([0], [1])) for lo, wt in aa_weights(img.shape[1], w)], 1)
    return np.stack([np.tensordot(wt, rows[lo:lo + len(wt)], axes=([0], [0])) for lo, wt in aa_weights(img.shape[0], h)], 0)


def preprocess(crop):
    """(536, 384, 3) float 0..255 -> (3, 224, 224) normalised."""
    x = resize_aa(crop, RS_W, RS_H)[CROP_TOP:CROP_TOP + 224]
    return ((x / 255.0 - MEAN) / STD).transpose(2, 0, 1).astype(np.float32)


def _erf(x):
    # Abramowitz & Stegun 7.1.26 (|error| < 1.5e-7); Swift uses Foundation's erf
    s = np.sign(x); x = np.abs(x)
    t = 1.0 / (1.0 + 0.3275911 * x)
    y = 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * np.exp(-x * x)
    return s * y


def _ln(x, g, b, eps=1e-5):
    m = x.mean(-1, keepdims=True); v = ((x - m) ** 2).mean(-1, keepdims=True)
    return (x - m) / np.sqrt(v + eps) * g + b


def rope_tables(grid=14, head_dim=64, temperature=100.0):
    """sin, cos (grid*grid, head_dim): timm RotaryEmbeddingDinoV3, half layout, coords in [-1, 1]."""
    q = head_dim // 4
    periods = temperature ** (2.0 * np.arange(q, dtype=np.float32) / (head_dim // 2))
    c = (np.arange(grid, dtype=np.float32) + 0.5) / grid
    hh, ww = np.meshgrid(c, c, indexing='ij')
    coords = np.stack([hh, ww], -1).reshape(-1, 2) * 2.0 - 1.0
    ang = (2 * math.pi * coords[:, :, None] / periods[None, None, :]).reshape(-1, 2 * q)
    ang = np.concatenate([ang, ang], 1)
    return np.sin(ang).astype(np.float32), np.cos(ang).astype(np.float32)


class Matcher:
    """DINOv3 ViT-S/16 (timm Eva, 4 register tokens, RoPE, LayerScale, avg pool of patch tokens) + 384->512 projection."""
    HEADS, PREFIX, LIMIT = 6, 5, 64000.0

    def __init__(self, path):
        self.p = read_safetensors(path)
        self.sin, self.cos = rope_tables()

    def __call__(self, x):
        """x (3, 224, 224) -> unit 512-d."""
        p = self.p
        g = 224 // 16
        patches = x.reshape(3, g, 16, g, 16).transpose(1, 3, 0, 2, 4).reshape(g * g, 3 * 256)
        t = patches @ p['backbone.patch_embed.proj.weight'].reshape(384, -1).T + p['backbone.patch_embed.proj.bias']
        t = np.concatenate([p['backbone.cls_token'][0], p['backbone.reg_token'][0], t], 0)
        n, d = t.shape; hd = d // self.HEADS
        for i in range(12):
            b = f'backbone.blocks.{i}.'
            y = _ln(t, p[b + 'norm1.weight'], p[b + 'norm1.bias'])
            qkv = (y @ p[b + 'attn.qkv.weight'].T).reshape(n, 3, self.HEADS, hd).transpose(1, 2, 0, 3)
            q, k, v = qkv[0], qkv[1], qkv[2]
            for z in (q, k):
                pt = z[:, self.PREFIX:]
                rot = np.concatenate([-pt[..., hd // 2:], pt[..., :hd // 2]], -1)
                z[:, self.PREFIX:] = pt * self.cos + rot * self.sin
            s = np.clip(q @ k.transpose(0, 2, 1) / math.sqrt(hd), -self.LIMIT, self.LIMIT)
            s = np.exp(s - s.max(-1, keepdims=True)); s /= s.sum(-1, keepdims=True)
            a = (s @ v).transpose(1, 0, 2).reshape(n, d)
            t = t + p[b + 'gamma_1'] * (a @ p[b + 'attn.proj.weight'].T + p[b + 'attn.proj.bias'])
            y = _ln(t, p[b + 'norm2.weight'], p[b + 'norm2.bias'])
            y = y @ p[b + 'mlp.fc1.weight'].T + p[b + 'mlp.fc1.bias']
            y = 0.5 * y * (1.0 + _erf(y / math.sqrt(2.0)))
            t = t + p[b + 'gamma_2'] * (y @ p[b + 'mlp.fc2.weight'].T + p[b + 'mlp.fc2.bias'])
        t = _ln(t, p['backbone.norm.weight'], p['backbone.norm.bias'])
        f = t[self.PREFIX:].mean(0) @ p['proj.weight'].T
        return (f / np.linalg.norm(f)).astype(np.float32)


class Index:
    """scanner/index.f16 (rows x 512, little-endian float16, unit length) + scanner/prints.txt (one print per row)."""

    def __init__(self, folder):
        folder = Path(folder)
        self.prints = folder.joinpath('prints.txt').read_text(encoding='utf-8').split('\n')
        self.matrix = np.fromfile(folder / 'index.f16', '<f2').reshape(len(self.prints), 512).astype(np.float32)

    def search(self, f):
        sims = self.matrix @ f
        top = np.argsort(-sims, kind='stable')[:TOP_ROWS]
        out, seen = [], set()
        for r in top:
            pr = self.prints[r]
            if pr in seen:
                continue
            seen.add(pr); out.append((pr, float(sims[r])))
            if len(out) == MAX_CANDIDATES:
                break
        return out


def portrait_turns(quad):
    """The quad's corners sorted by angle round the centre, rolled so q0->q1 is a short edge; that turn and the
    half turn (the card upside down)."""
    q = np.asarray(quad, np.float64)
    c = q.mean(0)
    q = q[np.argsort(np.arctan2(q[:, 1] - c[1], q[:, 0] - c[0]), kind='stable')]
    s = 0 if np.linalg.norm(q[1] - q[0]) <= np.linalg.norm(q[2] - q[1]) else 1
    return [np.roll(q, -s, 0), np.roll(q, -(s + 2), 0)]


def scan(img, quad, matcher, index):
    """-> (candidates [(print, sim)], chosen turn 0/1, embedding)."""
    best = None
    for turn, q in enumerate(portrait_turns(quad)):
        f = matcher(preprocess(warp(img, q)))
        c = index.search(f)
        if best is None or c[0][1] > best[0][0][1]:
            best = (c, turn, f)
    return best
