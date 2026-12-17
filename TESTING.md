# Testing

| Layer | Where | Runs on |
|---|---|---|
| Pipeline (fixture catalog invariants, pack round trip) | `pipeline/test_pipeline.py` | Windows locally and CI (macOS) |
| Unit: BinderEngine, PrintPlanner, gates and entry points, fixture catalog, pack format, collector level | `PocketArchiveTests/` | iOS Simulator (CI) |
| UI screenshot tour | `PocketArchiveUITests/ScreenshotTour.swift` | iOS Simulator (CI) |
| Repo hygiene | `scripts/check_repo.py` | CI and pre-push hook |

Tests fail the workflow. Logs and screenshots are uploaded even on failure.

## What is NOT tested

- No real-iPhone testing. Camera, printing at 100%, AVIF decoding speed on device, and importing the real 3 GB pack
  on a device have not been done.
- The simulator runs the **synthetic fixture** (5 sets, metadata only, no card images). It is not the production catalog.
  The production catalog import path is covered only by the format tests and the Python round trip.
- Scanner evaluation: not applicable. The scanner is gated off, and no evaluation numbers exist yet.

## Local commands

```powershell
python -m unittest discover -s pipeline -p "test_*.py" -v
python -I pipeline/build_catalog.py --root .. --fixture --out PocketArchive/Resources/Fixture/catalog.sqlite
```
