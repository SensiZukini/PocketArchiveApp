# Card scanner (gate: closed)

Upstream: `cardcorpus/pokemon-card-scanner` v1.2.3, release 2026-12-16, Hugging Face revision `6a315ae6`.

## What the app runs

`PocketArchive/Scanner/ScannerEngine.swift`, behind `Feature.scanner`:

1. **Detect**: Vision `VNDetectRectanglesRequest` (aspect 0.5–0.95, the largest card-shaped quad). It replaces
   upstream's QuadDet detector and its SIFT homography step.
2. **Straighten**: both portrait turns of the quad are warped to 384 × 536 (projective, bilinear), resized to 224 × 312
   with a triangle filter, and rows 44–267 are kept. This is upstream's `Resize(224) + CenterCrop(224)`.
3. **Fingerprint**: the CardCorpus matcher (a DINOv3 ViT-S/16 fine-tune: 4 register tokens, RoPE, LayerScale, mean
   of the patch tokens, then 384→512) runs in Swift with Accelerate. It reads the release's `matcher.safetensors`
   unchanged. The turn whose best index match is higher wins, which is upstream's rule when no orientation head is used.
4. **Retrieve**: cosine similarity against the pack's index, which keeps only English and Japanese rows: 83,494
   fingerprints covering 51,937 cards, every one of them a catalog card id. The scanner takes the top 20 rows,
   keeps one entry per card, and returns at most 10.
5. **Show**: if the best similarity is ≥ 0.70 (upstream's `junk_sim`), the top 5 cards are listed with their
   similarity, and the user picks one. Below 0.70 the app says "no reliable match" and lists nothing. It never picks a
   card on its own, and similarity is not shown as a probability.

Upstream's number reader, print picker, 1st Edition and reverse-holo checks and print verifier are **not** ported.
Without them, reprints that share one picture tie on similarity. The list shows each one with its set and number,
so the user can tell them apart.

### Why not ONNX Runtime or Core ML

- ONNX Runtime for iOS: Microsoft's Swift package repo (`onnxruntime-swift-package-manager`) has been gone since
  about 2026-11-18, and only third-party mirrors remain. `download.onnxruntime.ai` fails its TLS certificate check,
  and the GitHub releases contain no iOS binaries. Building it from source in CI was not attempted.
- Core ML: coremltools 9 has no Windows wheel and none for Python 3.14, and the owner has no Mac. Converting in CI
  would publish converted weights from a public repo's runner.
- A plain Swift forward pass needs no conversion, no third-party code and no derived weights. The numpy version of
  the same code matches PyTorch exactly (cosine 1.000000 on the same input). With the app's own preprocessing it
  reaches 0.99999.

## Files and where they live

`pipeline/build_scanner.py` downloads the pinned release files, checks each one against its pinned SHA-256, and writes
`matcher.safetensors`, `index.f16`, `prints.txt`, `config.json` and the licences (LICENSE.md, NOTICE, DINOv3 License,
Apache-2.0) to a local folder. `build_pack.py --scanner <folder>` adds them to the pack under `scanner/`, about 175 MB.
None of these files are in the repo: `scripts/check_repo.py` blocks `.safetensors` files and anything over 3 MB.

## Licences

The matcher is under the DINOv3 License (19 Aug 2025). It grants the rights to "use, reproduce, distribute, copy,
create derivative works of, and make modifications to" the model. Any distribution must carry the licence text.
Installing the unchanged weights on the owner's own iPhone is allowed, and the pack includes the licence and NOTICE.
The model is not converted. The licence's reverse-engineering clause covers discovering the underlying components,
and running the published architecture on its published weights does not do that. The index is CC BY 4.0, and the
other models, which are not used, are Apache-2.0. This is not legal advice.

## Evaluation

**There are no real held-out photos.** 50,139 of the 50,179 local 480 px pictures, and 14,366 of the 14,368 960 px ones,
are in the scanner's own index. The 40 that are not are card backs or cards the index lacks, so they can only serve
as negatives.

The test set is therefore synthetic (`pipeline/scanner_eval.py`, list in `pipeline/scanner_baseline.json`, seed 20261217):

- 150 random English and Japanese catalog pictures, each composited into a 1200 × 900 photo: a coloured background,
  ±25° rotation, a quarter of them upside down, perspective jitter, a glare band and blur.
- 40 negatives: the local pictures the index does not hold.

**Leakage:** the positives are in the index. The numbers below measure the port and its robustness to these
distortions. **They do not measure accuracy on real photos.**

| Pipeline, same 190 photos | Top-1 | Top-3 | Wrong set | Wrong language | Negatives above the floor |
|---|---|---|---|---|---|
| Upstream full Python scanner (QuadDet, number reader, picker, verifier) | 98.0% | 98.0% | n/a | n/a | 1/40 labelled `sure` |
| App pipeline, numpy reference, known quad (`scanner_ref.py`) | 94.7% (142/150) | 98.0% | 5.3% | 0% | 9/40 (22.5%) |
| App pipeline, Swift in the iOS simulator: known quad, then the Vision quad | see the parity row in FEATURE_VERIFICATION.md | | | | |

All 8 top-1 misses of the reference picked a card with the **same painting** (the same catalog `painting_id`), such as
Base Set 2 against Base Set, a starter deck against its booster print, or a Prize Pack against its original. The right
card came second in 5 of the 8. In the other 3 (two Prize Pack cards and one starter-set card) it fell outside the top 10. The lowest positive similarity was 0.925. The highest negative was 0.935: a Split Earth card the index
lacks, whose neighbouring card is in the index. Real photos will score lower than these leaked pictures, so the floor
can't be calibrated without them.

Latency for the numpy reference on the development PC's CPU was 0.95 s per photo (two matcher passes).

## Why the gate stays closed

1. There is no real-photo evaluation. Every number above comes from leaked synthetic photos.
2. Coverage: 1,918 of the 53,855 catalog cards (1,480 English, 438 Japanese) have no fingerprint in the index. The
   scanner can never name them. That falls short of the all-or-nothing rule.
3. Nothing has been tested on an iPhone camera.

To open it: photograph a labelled set of owned cards (EN and JA, vintage and modern, sleeves, glare), score the
Swift pipeline on those photos, record top-1 and false accepts by language here, and decide how to treat the
uncovered cards.
