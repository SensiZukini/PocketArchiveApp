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
- `Shell/` RootView: content and the bottom bar sit in one `VStack`, so content never scrolls under the bar.
- `Catalog/` SQLite, models, CatalogStore, FeatureGates (all entry points derived here), PackImporter.
- `Explore/`, `Card/`, `Collection/`, `Binder/` (BinderEngine is pure and unit-tested; PrintPlanner is pure), `Lists/`, `Profile/`.
- `Design/` Theme (3 palettes, light/dark, subtle/colorful, density), components, ImageLoader (ImageIO downsampling, 96 MB NSCache).

## Launch arguments (UI tests)

`-uiTesting` (in-memory user store + bundled fixture + fixture banner), `-openCard <card id>`, `-openSet <set id>`,
`-openRoute binders|wishlist|about|dataStatus|imageHealth|species:N|cameos:N|connecting:ID|artist:ID`.
Routes into closed sections are ignored.

## Not built yet

Scanner (gated), Supabase accounts/sync, artists gallery, cameo/connecting galleries, prices, discovery features.
