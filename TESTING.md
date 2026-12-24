# Testing

| Layer | Where | Runs on |
|---|---|---|
| Pipeline (fixture catalog invariants, pack round trip) | `pipeline/test_pipeline.py` | Windows locally and CI (macOS) |
| Unit: BinderEngine, PrintPlanner, gates and entry points, fixture catalog, pack format, packs in parts, card text, collector level | `PocketArchiveTests/` | iOS Simulator (CI) |
| Scanner: following cards in the live picture, taking each once | `PocketArchiveTests/ScanTrackerTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: the cards waiting to be added; outlines on screen | `PocketArchiveTests/ScanBasketTests.swift` | iOS Simulator (CI) |
| Scanner: which of a card's versions its finish points to, and when to ask | `PocketArchiveTests/ScanVersionTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: the real Core ML models on 48 labelled cards, as photos and live | `tools/scanner-check/ScannerModelsTests.swift`, `mac-tests.sh` | Straight on a Mac (CI job `scanner`, label `scanner`) |
| Scanner: each model answers in the app as it does in PyTorch (the finish model with stand-in weights; the real ones are only in the pack) | `testEachModelAnswersAsPyTorchDoes`, `tools/scanner-check/expected.py` | the same job |
| Scanner: accuracy on labelled photos of real cards with the app's own code | `tools/scanner-check/` | Linux or macOS, by hand; results in `docs/SCANNER_RESEARCH.md` |
| Prices: once a day, many sets to a request, offline | `PocketArchiveTests/PriceRenewalTests.swift` | iOS Simulator (CI) |
| Installing a pack through the app: a whole one, then a newer one in parts with one part missing at first | `PocketArchiveUITests/PackInstallTests.swift`, `scripts/make_ci_packs.py` | iOS Simulator (CI `checks` job) |
| UI screenshot tour | `PocketArchiveUITests/ScreenshotTour.swift` | iOS Simulator (CI) |
| Screenshots with artwork: every main screen with generated card pictures and a made-up collection | `PocketArchiveUITests/DemoTour.swift`, `scripts/make_demo_pack.py` | iOS Simulator (CI `test` job) |
| Repo hygiene | `scripts/check_repo.py` | CI and pre-push hook |
| Python lint (pyflakes) | `pipeline/`, `scripts/` | CI (Build unsigned IPA) |

Tests fail the workflow. Logs and screenshots are uploaded even on failure. The lines `SCANNER_PHOTOS` and `SCANNER_LIVE` in the scanner job's log also give the time per page and per frame (optimised build, on the Intel Mac on its processor only).

## What is NOT tested

- No real-iPhone testing. Camera, printing at 100%, AVIF decoding speed on device, and importing the real pack
  on a device have not been checked by the project; only the user can.
- The simulator runs the **synthetic fixture** (5 sets, metadata only, no card images). It is not the production catalog.
  The production catalog import path is covered only by the format tests and the Python round trip.
- Scanner: with a real iPhone camera only tried out by the owner, not counted. Accuracy was measured on photos other people took.

## Local commands

```powershell
python -m unittest discover -s pipeline -p "test_*.py" -v
python -I pipeline/build_catalog.py --root .. --fixture --out PocketArchive/Resources/Fixture/catalog.sqlite
```
