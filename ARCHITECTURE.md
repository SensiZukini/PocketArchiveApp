# Architecture

## Two stores

- **Reference catalog** (read-only SQLite, ~89 MB): `sets`, `cards`, `variants`, `species`, `artists`,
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
build_pack.py        catalog.sqlite + images + species art -> .papack
```

## Asset pack (`.papack` v1)

`PAPACK01 | u64 manifest length | manifest JSON | entries back to back`. The manifest lists every entry
(path, size, sha256). On the iPhone, `PackImporter`:

1. checks free space for what's left, plus 10%,
2. streams each entry into `Application Support/Catalog/staging`, verifying its sha256,
3. saves its progress every 250 entries (choosing the same file again resumes),
4. opens and checks the staged catalog (schema, not a fixture),
5. atomically swaps staging in for `active` (`replaceItemAt`). The old catalog is removed only after the swap.

The catalog folder is excluded from iCloud backup. The app works without a pack: Collection, Binders, Lists and
Profile need no catalog. Catalog sections stay hidden until a pack is installed.

## App structure

- `App/` AppModel (catalog, gates, scope, navigation paths, launch arguments).
- `Shell/` RootView: a floating tab bar over the pages. Every tab stays alive, and `barInset` tells each page how much room
  the bar needs. `Screen` lists the pages reached with one of the user's own records; `Route` lists the ones that can be deep-linked.
- `Catalog/` SQLite, models, CatalogStore, FeatureGates (all entry points derived here), PackImporter.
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

## Not built yet

Supabase accounts and sync. The scanner is in the code, but its gate stays closed until it is validated on an iPhone.
