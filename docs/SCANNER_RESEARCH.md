# Card scanner

What the scanner is, why this one, and how well it does. The gate opens when the catalog is built with the scanner's files
(`enrich_catalog.py --scanner`).

## The model

CardCorpus Scanner v1.2.5, release 2026-12-23 (`github.com/cardcorpus/pokemon-card-scanner` at `e30a65f3`, weights at Hugging
Face revision `a8060e1f`). It is the only open one found that names the exact printing (set, number and language), covers
Japanese and English back to 1996, runs without a server and may be put on a phone.

Others looked at on 2026-12-24: two CLIP/ViT classifiers on Hugging Face that report 94 to 96% on their own small test sets,
hash-matching projects that need a clean crop, and Ximilar, a paid online service. None names printings as well or as widely.

It is not one model but five, and the rules between them:

1. **Detector**: the four corners of every card in the picture, also in sleeves and binder pages.
2. **Matcher** (a DINOv3 ViT-S/16 fine-tune): a fingerprint of the flattened card, compared with 97,000 reference fingerprints.
3. **Number reader**: the collector number, read at six places in several crops that vote.
4. **Language classifier**: which language the card is printed in.
5. **Picker** (another ViT): tells prints of the same artwork apart, such as Base Set and Base Set 2.

Then the number, the language, the picker and the sets of the cards beside it settle which printing it is.

A sixth model is this app's own, because the release has none for it: **finish**, whether the card is plain, a holo, a reverse holo,
or one with a Poké Ball, Master Ball or symbol pattern. See "Normal, holo or reverse holo" below.

## In the app

`PocketArchive/Scanner/` is a Swift port of all of it, not of a part:

| File | What |
|---|---|
| `ScanGeometry`, `CardDetector`, `NumberReader`, `ScanIndex`, `ScanFusion`, `CardScanner` | the scanner itself, in plain Swift; also builds on Linux |
| `CoreMLScanModels` | the models as Core ML, compiled once on the phone |
| `NumberLayers` | the number reader's last layers (an LSTM), worked out with Accelerate: Core ML is very slow at them |
| `CardFinish`, `ScanVersion` | what the finish model saw, and which of the card's versions that makes it |
| `ScanTracker`, `ScannerReader` | follows the cards in the live picture and takes each one once |
| `CameraFeed`, `ScanSession`, `ScanScreen` | camera, state, the screen |
| `ScanBasket`, `ScanReview` | the cards scanned so far; nothing joins the collection before the user adds it |
| `DemoScan` (debug builds) | drawn cards and a stand-in for the models, for screenshots and UI tests |

Three rules are the app's own:

- **Original first.** Some reprints carry the original's picture, name *and* number (World Championship decks, Prize Packs
  without a stamp). A picture can't tell those apart, so the original is named and the reprints are offered.
- **Taking a card.** A sure reading whose number was read and agrees is taken at once. Anything less must come out the same
  twice; what still isn't settled after five readings is taken and marked "Not sure. Have a look".
- **Which version.** Only the finishes the card was printed in are weighed against each other, so a card with one version is never
  asked about. Up to eight looks at the foil are averaged while the card lies still, since foil changes with the light. Below 80% the app
  fills in the likelier one and asks "Which version is it?"; the versions are one tap apart under the scanned card. What the user
  picks stays. A normal and a reverse holo of the same card are counted as two cards.

**Speed.** Core ML can't run the number reader's last layers (a two-way LSTM) on the Neural Engine, and is slow at them elsewhere: in the
simulator they took over 400 seconds a card, everything else together about 30. `build_scanner.py` therefore also writes the reader in two
halves: the picture layers as Core ML, and the rest as plain numbers that `NumberLayers.swift` works out with Accelerate. Number,
printing, language, stamp and finish are looked at in parallel. How much that saves on an iPhone is for the owner to say.

`pipeline/build_scanner.py` downloads the pinned release, checks every file's SHA-256, keeps the English and Japanese references
and converts the models to Core ML, all but the language model in 16 bits. `build_pack.py --scanner` puts the result into the pack (about 213 MB). None of it is in
the repo.

## How well it does

**1,290 photos of real cards** nobody trained on for this app: eBay listings, graded slabs, binder pages and single cards taken
with a phone, from public labelled test sets (CC BY-NC; used here for measuring only, not kept in the repo). Run with the app's own
Swift code and the original weights through `tools/scanner-check/check.py`. "Right" is the exact printing: set, number, language.

| Photos | | Reference program | App, reference rules | App as it is | Right one among the first five |
|---|---|---|---|---|---|
| eBay listings | 169 | 99.4% | 99.4% | 99.4% | 99.4% |
| Graded slabs | 227 | 98.7% | 98.7% | 98.7% | 98.7% |
| Single cards, phone | 703 | 98.3% | 98.2% | 99.3% | 100% |
| Binder pages, phone | 191 | 90.1% | 90.1% | 93.2% | 98.4% |
| **All** | **1,290** | **97.3%** | **97.2%** | **98.3%** | **99.5%** |

- "97.2%" is the figure to quote. The original-first rule was made after looking at mistakes on these photos, so the higher
  figure with it is not an independent test of that rule.
- Most mistakes name the same card in another set, and most of those are marked as unsure. On binder pages the photos are small
  and glossy; the right card is among the first five 98.4% of the time, and the review shows those.
- Of the answers it was sure about, 9 were wrong; some of those are labels that name an English card for a Japanese one.
- No right answer scored below 0.717 similarity. Below 0.70 the app says it can't place the card.

### Normal, holo or reverse holo

The finish model is a small ResNet (resnet10t, 10 MB) trained by `pipeline/train_finish.py` on 29,062 of the pack's own reference pictures.
Those are flat scans, so the script makes phone photos of them: foil that shines where that finish has it, uneven light, glare,
sleeves, blur. No photo of a real card was trained on.

Measured on the 514 phone photos above that carry a label for the finish, of cards that come in more than one (nearly all
Italian or English, 1999 to 2026; no Japanese ones). One look each, through the app's own code, with the model of 2026-12-26:

| Card is a | Photos | Right | Before (always the usual version) | App doesn't ask | Right when it doesn't ask |
|---|---|---|---|---|---|
| Normal | 397 | 99.0% | 99.0% | 96.7% | 99.7% |
| Reverse holo | 83 | 91.6% | 0% | 90.4% | 94.7% |
| Holo | 34 | 85.3% | 91.2% | 73.5% | 100% |
| **All** | **514** | **96.9%** | **82.5%** | **94.2%** | **99.0%** |

The reverse holos of the newest sets (Mega Evolution to Pitch Black) are a plain, finely brushed mirror without a rainbow, which looks like
an ordinary card when it reflects something bright. The owner found that the model of 2026-12-24 missed them. On the 25 photos of such cards
it got 23 right but was certain of only 13. There are hardly any pictures of them to learn from, so the made-up ones now show such a mirror
in all kinds of rooms, beside as many normal cards of the same sets. The present model gets all 25 right and is certain of 23. Of the 105
normal cards of these sets it gets 104 right, and none wrong without asking. It reads the cards themselves exactly as before (515 of 515).

- These photos are not an independent test of it: mistakes on them showed what the made-up photos lacked, and 8 labels of 2004 to 2006 cards
  were corrected because the photo shows the set logo only reverse holos carry.
- The live camera averages up to eight looks in changing light, which should do better than one. That has not been measured.
- What it still misses is mostly reverse holos photographed without any shine, and sets of 2003 and 2004 that no reference picture
  shows as a reverse holo.
- Poké Ball, Master Ball and energy symbol patterns are trained, but there were no photos of real ones to measure.
- Comparing the card with its reference pictures as well was tried and left out: it added little.

**The real Core ML models with the app's code**: the CI job `scanner` compares each model's answers with PyTorch's, then scans upstream's
six example pages, once as photos and once as a live picture, and fails unless all 48 English and Japanese cards come out right. It runs
straight on Macs (`tools/scanner-check/mac-tests.sh`), not in the iOS simulator: there, on an Intel Mac, Core ML answers the matcher with
zeros and the picker with nonsense, while the same files are right on that Mac outside the simulator. Why is not known.

What Core ML gets wrong. The first two are worked around, so that macOS 15 passes on both kinds of Mac. The third is open:

- On an Apple chip's processor the matcher answered "not a number": a softmax over 16-bit numbers up to 64,000. `build_scanner.py` takes
  every row's largest number off first. On 54 real cards that changes nothing (cosine 1.0000; in 16 bits as close to the original as before).
- On an Intel Mac the language model doesn't run in 16 bits, so it is kept in 32. That is also closer to the original: in 16 bits the app
  would have treated 10 of the 1,290 photographed cards differently.
- On macOS 26 the card finder ends the app inside Apple's own `libBNNS`, called by Core ML, before any answer arrives: on Intel Macs and
  on Macs with an Apple chip. A separate check on an Apple chip (2026-12-25) tried it in many forms. Every one that takes pictures of
  several sizes, as the scanner's does, crashed on every kind of processor. The one that takes a single size (960 × 1280) ran everywhere
  and gave nearly the same answers (alike to 0.9999). So the next scanner pack should have a card finder for each picture size, and the
  app pick the one that fits. The owner's iPhone ran the present one well; whether some iPhone with iOS 26 crashes like these Macs is
  not known, as they are virtual and have no Neural Engine. The two jobs stay in the list without counting.

Packs up to 2026-12-24 have both models in their old form, which finds the right cards on the owner's iPhone. An iPhone that runs that matcher
on its processor under iOS 17 or 18 would find nothing; the app then says so. The new forms have not been on an iPhone yet.

**On a real iPhone:** the owner tried preview 42 on 2026-12-24. Single cards came out right within 3 to 5 seconds, also ones with the same
artwork and different numbers, without freezing or noticeable heat. That is a first impression by one person, not a measurement.

**Not measured:** accuracy through an iPhone's camera over many cards, binder pages in the hand, foils, and cards behind strong glare.

## What it can't do

- 1,864 of the 53,855 catalog cards have no reference picture of their own. Most are reprints that carry the original's picture;
  the review offers every print of the same artwork, and any card can be picked by name or number.
- Foil needs light: a reverse holo that shines nowhere in the picture looks like a normal card. The app asks when it can't tell.
- Different foils of one kind (cosmos, cracked ice, mirror) and promo stamps are not told apart; the version can be changed by hand. The
  1st Edition stamp of English cards is recognised.
- Cards in other languages are matched to their English or Japanese print, with a note naming the language.

## Licences

Code and the four smaller models: Apache-2.0. Matcher: DINOv3 License, which allows use, changes and redistribution as long as its text
goes along; the pack carries it with LICENSE.md and NOTICE ("Built with DINOv3"). Reference fingerprints: CC BY 4.0, © The CardCorpus
Authors. This is not legal advice.
