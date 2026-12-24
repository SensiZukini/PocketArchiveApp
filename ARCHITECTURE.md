# Architecture

## Two stores

- **Reference catalog** (read-only SQLite, ~180 MB with card text, similar cards and colours): `sets`, `cards`, `variants`, `species`, `artists`,
  `card_artists`, `card_species`, `pieces`, `images`, `gates`, `meta`, and an FTS5 `card_search` table
  with the `trigram` tokenizer, so Japanese substring search works. Queries shorter than 3 characters
  fall back to `LIKE`. It is accessed through a small `SQLite3` wrapper (`Catalog/SQLiteDB.swift`), and
  every list query is paged or bounded.
- **Private user data** (SwiftData): `Holding`, `WishlistEntry`, `Binder` (layout encoded as JSON),
  `UserList`, `ActivityEvent`, `UserProfile`, `ImageReport`. Every field has a default so new versions migrate.
  If a store fails to open, it is moved aside, never deleted.

Identity: species, cards (printings), variants, paintings (shared artwork), images, artists and owned copies are
separate records linked by canonical ids. Nothing is derived from filenames or translated names.

## Data build (Windows, Python stdlib + pyarrow for one step)

```
audit.py             read-only audit -> PocketArchiveWork/audit
fetch_hf_missing.py  range-read only missing pictures from the pinned HF revision
build_catalog.py     snapshot -> catalog.sqlite (+ evidence-based gates); --fixture for CI
fetch_set_marks.py   set logos (960 px) and symbols (480 px)
compute_artwork.py   colours of every illustration, SigLIP 2 embedding of every painting
tag_contact_sheets.py  random samples per artwork tag, for the check by eye
build_scanner.py     the scanner's models as Core ML, its index and settings (Linux or macOS)
train_finish.py      the scanner's finish model (normal, holo, reverse holo), from the pack's own pictures
enrich_catalog.py    card text, links, distributions, cameos, similar cards, colours, tags -> catalog.sqlite
build_pack.py        catalog.sqlite + images + species art + scanner -> .papack, or numbered parts with --part-size;
                     --since <previous parts> puts what that pack lacks first
```

## Asset pack (`.papack`)

`PAPACK01 | u64 manifest length | manifest JSON | entries back to back`. The manifest lists every entry
(path, size, sha256). On the iPhone, `PackImporter`:

1. checks free space for what's left, plus 10%,
2. streams each entry into `Application Support/Catalog/staging`, verifying its sha256,
3. saves its progress every 250 entries (choosing the same file again resumes),
4. opens and checks the staged catalog (schema, not a fixture),
5. atomically swaps staging in for `active` (`replaceItemAt`). The old catalog is removed only after the swap.

**Format 2** is the same file cut into numbered parts (`part`, `parts` in the manifest; the same `catalog_sha256` in all).
Part 1 holds the catalog, whose `images.part` column says which part every picture is in. Staging keeps the parts that are
in, `StagedPack` records them, and step 5 runs when nothing is missing. Pictures the installed catalog already has with the
same sha256 are hard-linked into staging, so a part holding only those is never asked for. A different pack can't replace a
half-installed one until the user discards it.

**Format 3** adds the table `pack_files`: file, sha256, size and part of everything that isn't a card picture (artwork, logos, the
scanner), so those too are reused when unchanged and found missing when not. Formats 1 and 2 still install.

The catalog folder is excluded from iCloud backup. The app works without a pack: Collection, Binders, Lists and
Profile need no catalog. Catalog sections stay hidden until a pack is installed.

## App structure

- `App/` AppModel (catalog, gates, scope, navigation paths, launch arguments).
- `Shell/` RootView: a floating tab bar over the pages. Every tab stays alive, and `barInset` tells each page how much room
  the bar needs. `Screen` lists the pages reached with one of the user's own records; `Route` lists the ones that can be deep-linked.
- `Catalog/` SQLite, models, CatalogStore, FeatureGates (all entry points derived here), PackImporter.
- `Scanner/` the card scanner and its screens; which file does what is in `docs/SCANNER_RESEARCH.md`. It covers the whole screen
  (`AppModel.isScanning`) and is opened from Home and the collection, not from a tab. Scanned cards wait in `ScanBasket`
  (Application Support/Scans) until they are added.
- `Market/` prices. `PriceService` keeps the newest prices in Application Support/Prices. Once a day, when the app is opened or come
  back to, `AppModel.renewPrices` asks for those of every set in the collection, 64 sets to a request.
- `Explore/`, `Card/`, `Collection/`, `Binder/` (BinderEngine is pure and unit-tested; PrintPlanner is pure), `Lists/`, `Profile/`.
- `Design/` the look, in one place:
  - `Theme`: neutral paper and ink with one accent (a starter: Fire, Water or Grass), light/dark, card size. Gold means *collected*, everywhere.
  - `Energy`: the 18 Pokémon types with their colours and symbols; a page takes its light from the card or type on it.
  - `Foil`: finish diagrams and the tilt-driven sheen on a held card.
  - `Lettering`: Gill Sans for names and headings (it ships with iOS), Avenir Next for its figures.
  - `Components`: the shared kit (card tiles and grids, panels, progress, chips, filters, empty states).
  - `ImageLoader`: ImageIO downsampling, 96 MB NSCache, and the slip shown when a card has no picture of its own.

## Launch arguments (UI tests)

`-uiTesting` (in-memory user store + bundled fixture + fixture banner), `-openCard <card id>`, `-openSet <set id>`,
`-openRoute binders|wishlist|about|dataStatus|imageHealth|species:N|cameos:N|connecting:ID|artist:ID`.
Routes into closed sections are ignored.

Debug builds only: `-demoCatalog <folder>` opens a folder made by `scripts/make_demo_pack.py` (fixture data with generated
pictures, in-memory user store), and `-demoCollection` fills it with made-up copies, binders and lists. For screenshots.
`-demoScan` opens the scanner on drawn cards with a stand-in for the camera and the models; it also works with `-uiTesting`.

## Not built yet

Supabase accounts and sync.
