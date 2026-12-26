# Pocket Archive

A native SwiftUI (iOS 17+) archive for collectors of **physical** Pokémon cards in English and Japanese.
Unofficial fan project. Built entirely by GitHub Actions; no Mac needed.

The app contains no card images or catalog. Those come in a catalog pack, built on your own computer from data you
have the right to use and copied to your phone.

## Install the app

1. Download `PocketArchive-unsigned.ipa` from the latest `pocket-archive-build-N` release (it is ad-hoc signed; iOS 17 or later).
2. Sign and install it with your Apple ID using a sideloading tool such as Sideloadly or AltStore (free Apple ID: re-sign every 7 days).

CI installs and launches every build on an iOS simulator and installs a test pack through the app (the `test (checks)` job). That does not cover installing on a real iPhone.

## Build and install the catalog pack (Windows)

```powershell
cd "<Pocket Archiveq>"
python -I PocketArchiveApp\pipeline\audit.py --root .
python -I PocketArchiveApp\pipeline\build_catalog.py --root . --out PocketArchiveWork\pack\catalog.sqlite --image-hashes PocketArchiveWork\audit\image_hashes.csv
python -I PocketArchiveApp\pipeline\build_pack.py --root . --catalog PocketArchiveWork\pack\catalog.sqlite --out PocketArchiveWork\PocketArchive-catalog.papack
```

That is the plain catalog. For everything the app can show, do these between `build_catalog.py` and `build_pack.py`:

1. **Pictures at 960 px**: `fetch_hf_missing.py --missing <csv of image_id>` (needs `pip install pyarrow`), then `fetch_set_marks.py` for logos and symbols.
2. **Card text, reprint links, distributions, cameos**: `enrich_catalog.py`. It opens a section only when its data passed its checks.
3. **What the illustrations show**: `find_artwork.py` finds where the picture sits on every card (about half an hour on 4 cores),
   `compute_artwork.py pal` measures its colours and `emb` runs the SigLIP 2 vision model on it (over an hour), `scenes.py learn` recognises
   the scenes from artworks that were looked at one by one, and `build_artwork.py --into` puts scenes, colours and look-alikes into the
   catalog. The app has a copy of that data for catalogs without it (`PocketArchive/Resources/artwork.sqlite`).

Each script's first lines say how to call it. `--part-size 419400000` makes `build_pack.py` write numbered parts instead of one file of about 5 GB.

To include the card scanner (about 213 MB), first run `pipeline/build_scanner.py` on Linux or macOS (it downloads the pinned CardCorpus
scanner release, checks every file and converts its models to Core ML), then add `--scanner <its folder>` to both the
`enrich_catalog.py` and the `build_pack.py` line. Without it the app has no camera button. To have it tell normal, holo and reverse holo
cards apart, train that model with `pipeline/train_finish.py` first and hand it to `build_scanner.py --finish`. See `docs/SCANNER_RESEARCH.md`.

For an update, `build_pack.py --since <every part of the pack before>` puts everything that pack lacks into the first parts and
says how many of them an app with that pack needs; `--only-new` writes just those.

Copy the `.papack` file, or its parts, to the iPhone using any of:

- **OneDrive or iCloud Drive**: put it in a synced folder, then in the Files app on the iPhone tap the file once so it downloads.
- **Apple Devices app / iTunes file sharing** (USB): drag it into Pocket Archive's files. Data status then shows an **Install** button, no file picker needed (for a pack older than the installed one it only offers to delete the files).
- **USB drive** attached to the iPhone.

Then in the app: **Profile → Settings (the gear) → Data status → Choose pack files.** You can pick several at once. The import checks free
space, verifies every file's checksum, resumes if interrupted (choose the same file again), and switches catalogs only
after everything verifies. No server or account is needed.

A pack in parts can go in one part at a time, in any order; the catalog you have stays in use until the last one is in.
Start with part 1: it lets the app work out which pictures you already have and which parts you can skip. Once Data
status says a part is in, its file can be deleted.

## Bring a collection over from Collectr

Export your collection in Collectr as a CSV file, then **Profile → Settings → Import from Collectr**, or share the file to Pocket Archive.
You see which cards were recognized and where each portfolio goes before anything is added. Cards the file doesn't describe well enough are
asked about, never guessed. Copies you have already are skipped, so a later export can be imported again.

## Develop

`project.yml` (XcodeGen) generates the Xcode project in CI. Workflows: **Build unsigned IPA** and
**Simulator screenshots** (unit + UI tests on a synthetic fixture). Both run on pushes to `main` and on pull requests
to `main`. Only `main` publishes releases, except that a pull request with the `preview` label publishes a
`pocket-archive-preview-N` build of its current commit; its screenshots are in the `pr-<number>-screens` release. The slow `scanner` job (the real models inside the app) runs on a pull
request only when it has the `scanner` label. Xcode and XcodeGen versions are pinned in `.github/actions/setup-toolchain/action.yml`; Dependabot
proposes action updates monthly. The IPA's build number is the CI run number (Profile → Settings → Data status → App version).
Run `sh scripts/install_hooks.sh` once for the pre-push hygiene check.

Docs: [DATA_AUDIT](DATA_AUDIT.md) · [DATA_PROVENANCE](DATA_PROVENANCE.md) · [FEATURE_VERIFICATION](FEATURE_VERIFICATION.md) ·
[ARCHITECTURE](ARCHITECTURE.md) · [TESTING](TESTING.md) · [LICENSES](LICENSES.md) · [PROGRESS](PROGRESS.md)
