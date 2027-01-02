# The catalog pack

The app comes without cards. Names, sets, pictures and the scanner's models are in a **catalog pack**: a `.papack` file you build on your own
computer from data you have the right to use, and copy to your phone. It is for your own device; nobody publishes one here.

## Build it

The commands are for Windows; on macOS and Linux it is the same with `python3` and `/`. `--root` is the folder with your copy of the
[CardCorpus](https://cardcorpus.com) dataset (`<your data>` below).

```powershell
cd "<your data>"
python -I PocketArchiveApp\pipeline\audit.py --root .
python -I PocketArchiveApp\pipeline\build_catalog.py --root . --out PocketArchiveWork\pack\catalog.sqlite --image-hashes PocketArchiveWork\audit\image_hashes.csv
python -I PocketArchiveApp\pipeline\build_pack.py --root . --catalog PocketArchiveWork\pack\catalog.sqlite --out PocketArchiveWork\PocketArchive-catalog.papack
```

That is the plain catalog. For everything the app can show, do these between `build_catalog.py` and `build_pack.py`:

1. **Pictures at 960 px**: `fetch_hf_missing.py --missing <csv of image_id>` (needs `pip install pyarrow`).
   Set logos don't go into a pack: the app loads them from CardCorpus when it is allowed to, and shows the set's code and name otherwise.
2. **Card text, reprint links, distributions, cameos**: `enrich_catalog.py`. It opens a section only when its data passed its checks.
3. **What the illustrations show**: `find_artwork.py` finds where the picture sits on every card (about half an hour on 4 cores),
   `compute_artwork.py pal` measures its colours and `emb` runs the SigLIP 2 vision model on it (over an hour), `scenes.py learn` recognises
   the scenes from artworks that were looked at one by one, and `build_artwork.py --into` puts scenes, colours and look-alikes into the
   catalog. The app has a copy of that data for catalogs without it (`PocketArchive/Resources/artwork.sqlite`).

Each script's first lines say how to call it. `--part-size 419400000` makes `build_pack.py` write numbered parts instead of one file of about 5 GB.

To include the card scanner (about 213 MB), first run `pipeline/build_scanner.py` on Linux or macOS (it downloads the pinned CardCorpus
scanner release, checks every file and converts its models to Core ML), then add `--scanner <its folder>` to both the
`enrich_catalog.py` and the `build_pack.py` line. Without it the app has no camera button. To have it tell normal, holo and reverse holo
cards apart, train that model with `pipeline/train_finish.py` first and hand it to `build_scanner.py --finish`. See [the scanner notes](SCANNER_RESEARCH.md).

For an update, `build_pack.py --since <every part of the pack before>` puts everything that pack lacks into the first parts and
says how many of them an app with that pack needs; `--only-new` writes just those.

## Install it

The `.papack` file, or its parts, has to get into the app's own folder on the iPhone: **On My iPhone → Pocket Archive** in the Files app. Any of
these does it:

- **OneDrive or iCloud Drive**: put it in a synced folder, then in the Files app on the iPhone move it to On My iPhone → Pocket Archive.
- **Apple Devices app / iTunes file sharing** (USB): drag it into Pocket Archive's files.
- **USB drive** attached to the iPhone: move it over in the Files app.

Then in the app: **Profile → Settings (the gear) → Catalog pack → Install.** (For a pack older than the installed one it only offers to delete the
files.) Files can also be picked from elsewhere there, but on some phones, depending on how the app was signed, the picker hands nothing over.
The import checks free
space, verifies every file's checksum, resumes if interrupted (choose the same file again), and switches catalogs only
after everything verifies. No server or account is needed.

A pack in parts can go in one part at a time, in any order; the catalog you have stays in use until the last one is in.
Start with part 1: it lets the app work out which pictures you already have and which parts you can skip. Once Data
status says a part is in, its file can be deleted.

### Without all of its pictures

Most parts of a big pack hold nothing but card pictures. The app says which parts it can't do without, and once those are in it offers to
**use the pack without the others**. Pictures it lacks then load from CardCorpus when a page shows them, each one once (**Settings → Card
pictures**, where that can be limited to Wi‑Fi or switched off). The other parts can still be added at any time. On the same page the pack's
pictures can be taken off the phone again; those of your own cards stay.
