# Pocket Archive

A native SwiftUI (iOS 17+) archive for collectors of **physical** Pokémon cards in English and Japanese.
Unofficial fan project. Built entirely by GitHub Actions; no Mac needed.

The app contains no card images or catalog. You build a catalog pack on your own PC from data you have
the right to use, and copy it to your phone.

## Install the app

1. Download `PocketArchive-unsigned.ipa` from the latest `pocket-archive-build-N` release (it is ad-hoc signed; iOS 17 or later).
2. Sign and install it with your Apple ID using a sideloading tool such as Sideloadly or AltStore (free Apple ID: re-sign every 7 days).

CI installs and launches every build on an iOS simulator and installs a test pack through the app (`install-test` job). That does not cover installing on a real iPhone.

## Build and install the catalog pack (Windows)

```powershell
cd "<Pocket Archiveq>"
python -I PocketArchiveApp\pipeline\audit.py --root .
python -I PocketArchiveApp\pipeline\build_catalog.py --root . --out PocketArchiveWork\pack\catalog.sqlite --image-hashes PocketArchiveWork\audit\image_hashes.csv
python -I PocketArchiveApp\pipeline\build_pack.py --root . --catalog PocketArchiveWork\pack\catalog.sqlite --out PocketArchiveWork\PocketArchive-catalog.papack
```

To include the card scanner's files (about 175 MB; the Scan tab still only appears once its gate opens), first run
`python -I PocketArchiveApp\pipeline\build_scanner.py --out PocketArchiveWork\scanner-pack --catalog PocketArchiveWork\pack\catalog.sqlite`
(numpy only; it downloads the pinned CardCorpus scanner release and checks every file) and add `--scanner PocketArchiveWork\scanner-pack`
to the `build_pack.py` line. See `docs/SCANNER_RESEARCH.md`.

(`pipeline/fetch_hf_missing.py` fills missing pictures from the pinned Hugging Face revision; it needs `pip install pyarrow`.)

Copy the `.papack` file (about 3 GB) to the iPhone using any of:

- **OneDrive or iCloud Drive**: put it in a synced folder, then in the Files app on the iPhone tap the file once so it downloads.
- **Apple Devices app / iTunes file sharing** (USB): drag it into Pocket Archive's files. Data status then shows an **Install <file>** button, no file picker needed.
- **USB drive** attached to the iPhone.

Then in the app: **Profile → Data status → Choose pack file.** The import checks free space
(about 3.3 GB needed), verifies every file's checksum, resumes if interrupted (choose the same file again), and
switches catalogs only after everything verifies. No server or account is needed.

## Develop

`project.yml` (XcodeGen) generates the Xcode project in CI. Workflows: **Build unsigned IPA** and
**Simulator screenshots** (unit + UI tests on a synthetic fixture). Both run on pushes to `main` and on pull requests
to `main`. Only `main` publishes releases, except that a pull request with the `preview` label publishes a
`pocket-archive-preview-N` build of its current commit; its screenshots are in the `pr-<number>-screens` release. The slow scanner-parity job runs on a pull request only when it has the
`scanner` label. Xcode and XcodeGen versions are pinned in `.github/actions/setup-toolchain/action.yml`; Dependabot
proposes action updates monthly. The IPA's build number is the CI run number (Profile → Data status → App version).
Run `sh scripts/install_hooks.sh` once for the pre-push hygiene check.

Docs: [DATA_AUDIT](DATA_AUDIT.md) · [DATA_PROVENANCE](DATA_PROVENANCE.md) · [FEATURE_VERIFICATION](FEATURE_VERIFICATION.md) ·
[ARCHITECTURE](ARCHITECTURE.md) · [TESTING](TESTING.md) · [LICENSES](LICENSES.md) · [PROGRESS](PROGRESS.md)
