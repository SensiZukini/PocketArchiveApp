# Scanner research (gate: closed)

Upstream: `cardcorpus/pokemon-card-scanner` v1.2.3 (16 Dec 2026), models on HF `cardcorpus/pokemon-card-scanner` (~576 MB).

## Pipeline (from upstream SPEC.md)

1. QuadDet detector (MobileNetV4-small, 1.4M params): longer side 1280, grey-114 padding, conf 0.20.
2. Warp to 384×536 in four rolls → DINOv3 ViT-S/16 matcher (21.8M) → 512-d L2 fingerprint; orientation head picks upright.
3. Cosine retrieval against `index/embeddings.npy` (float16, 258,632 rows), top 20 rows → ≤10 prints.
4. Re-straighten at 960×1340; CRNN number reader (48 px strips).
5. PE-Core S/16 print picker (448×320) for groups of near-identical prints.
6. Fused score = sim + Σ weight×feature (num 0.2, numfit 0.2, pick 0.1, verify 0.1, …), SIFT homography verifier.
7. Quality labels: `sure`, `printing_unclear`, `unsure`, `likely_wrong`, `back`. These are rules, **not calibrated probabilities**.

## Mapping to our catalog

Upstream candidate `print` = `<set id>/<card id>`, which is exactly our canonical card id. The index covers 16 languages;
the app must drop every candidate whose catalog is not `english`/`japanese` before ranking.

## iOS feasibility (not yet done)

- Upstream converts each model to ONNX at first use, so ONNX Runtime for iOS (MIT, Swift Package) is the shortest path.
  Core ML conversion is an option to measure later. No Neural Engine claims without measurement.
- SIFT + homography has no first-party iOS equivalent. Options: Vision feature matching is not equivalent, so either
  drop the verifier (and re-measure accuracy) or bundle OpenCV (size cost).
- Models plus index would ship as a separate, locally built model pack (like the catalog pack), never in the IPA or a public release.

## Licences

- Code: Apache-2.0. Detector, picker, readers and `pipeline.json`: Apache-2.0. Index: CC BY 4.0.
- Matcher: DINOv3 License (copy in the HF repo, dated 19 Aug 2025). It allows derivatives and redistribution if the
  licence text accompanies them. It has a reverse-engineering clause and trade-control limits. Format conversion is not
  mentioned explicitly. This is not legal advice; the owner should review it before any model pack is distributed.

## Evaluation plan (prerequisite for opening the gate)

- Baseline: run the Python reference on a labelled real-photo set the owner captures (EN/JA, vintage/modern, sleeves,
  glare, rotation, blur, backs, non-cards). Catalog images must not be used as test inputs, because they are in the index (leakage).
- Report top-1/top-3, wrong-language and wrong-set rates, abstentions, false accepts and latency, per device and split.
- iOS port must match the reference's rankings on the same photos before the gate opens.

No real-photo set exists yet, so **no evaluation numbers exist**.
