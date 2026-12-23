# Testing

| Layer | Where | Runs on |
|---|---|---|
| Pipeline (fixture catalog invariants, pack round trip) | `pipeline/test_pipeline.py` | Windows locally and CI (macOS) |
| Unit: BinderEngine, PrintPlanner, gates and entry points, fixture catalog, pack format, packs in parts, card text, collector level | `PocketArchiveTests/` | iOS Simulator (CI) |
| Scanner: geometry, resize and index search; Swift matcher against the numpy reference on 190 synthetic photos | `PocketArchiveTests/ScannerTests.swift` (parity part runs only in the CI `scanner-parity` job) | iOS Simulator (CI) |
| Scanner reference and evaluation set | `pipeline/scanner_ref.py`, `pipeline/scanner_eval.py`, `pipeline/scanner_baseline.json` | Windows locally and CI (macOS) |
| Installing a pack through the app: a whole one, then a newer one in parts with one part missing at first | `PocketArchiveUITests/PackInstallTests.swift`, `scripts/make_ci_packs.py` | iOS Simulator (CI `checks` job) |
| UI screenshot tour | `PocketArchiveUITests/ScreenshotTour.swift` | iOS Simulator (CI) |
| Screenshots with artwork: every main screen with generated card pictures and a made-up collection | `PocketArchiveUITests/DemoTour.swift`, `scripts/make_demo_pack.py` | iOS Simulator (CI `test` job) |
| Repo hygiene | `scripts/check_repo.py` | CI and pre-push hook |
| Python lint (pyflakes) | `pipeline/`, `scripts/` | CI (Build unsigned IPA) |

Tests fail the workflow. Logs and screenshots are uploaded even on failure. The scanner-parity summary line (`SCANNER_PARITY`) also reports the median and maximum time of one scan (`scan_ms_*`, optimised build, simulator); compare it between builds before and after matcher changes.

## What is NOT tested

- No real-iPhone testing. Camera, printing at 100%, AVIF decoding speed on device, and importing the real pack
  on a device have not been checked by the project; only the user can.
- The simulator runs the **synthetic fixture** (5 sets, metadata only, no card images). It is not the production catalog.
  The production catalog import path is covered only by the format tests and the Python round trip.
- Scanner: only **synthetic** photos, made from catalog pictures that are in the scanner's own index (leakage), plus 40
  negatives. No real-photo set and no iPhone camera test. Numbers are in `docs/SCANNER_RESEARCH.md`.

## Local commands

```powershell
python -m unittest discover -s pipeline -p "test_*.py" -v
python -I pipeline/build_catalog.py --root .. --fixture --out PocketArchive/Resources/Fixture/catalog.sqlite
```
