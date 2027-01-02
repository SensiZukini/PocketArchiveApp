# Architecture

## Two stores

- **Reference catalog** (read-only SQLite, ~230 MB with card text): `sets`, `cards`, `variants`, `species`, `artists`,
  `card_artists`, `card_species`, `pieces`, `images`, `gates`, `meta`, and an FTS5 `card_search` table
  with the `trigram` tokenizer, so Japanese substring search works. Queries shorter than 3 characters
  fall back to `LIKE`. It is accessed through a small `SQLite3` wrapper (`Catalog/SQLiteDB.swift`), and
  every list query is paged or bounded.
- **Illustrations** (`Catalog/ArtStore.swift`): one row per artwork, however often it was printed: where it sits on its cards, its
  colours, its scenes, what looks like it, which ones are the same drawing. The tables are in the catalog, or, for older catalogs, in the
  app's own `Resources/artwork.sqlite`, attached beside it. Numbers and ids only.
- **Private user data** (SwiftData): `Holding`, `WishlistEntry`, `Binder` (layout encoded as JSON),
  `UserList`, `ActivityEvent`, `UserProfile`, `ImageReport`, `ArtPick` (a decision about an artwork: saved, skipped, still secret).
  Every field has a default so new versions migrate; `PersistenceTests` open a store that build 47 wrote.
  If a store fails to open, it is moved aside, never deleted. Two things live in files beside the store: scans that wait
  (`Scans/`) and spreads being designed (`Spreads/`, one file each).
  A backup (`Model/BackupService.swift`) is one JSON file with all of it except waiting scans. Restoring adds what is missing here and
  changes nothing that is: a copy or a wish is known by its id (files of builds up to 104 have none: there by its card, the moment it was
  made and what it says), and a binder or list that looks different comes back beside the present one as “… (backup)”. Everything is read
  before the first change, and all of it is saved in one piece or not at all (`ModelContext.inOnePiece`).
  `Model/WeeklyBackup` writes the same file every seven days, when the app is opened, into Documents/Backups or a folder chosen in Files
  (kept as a bookmark). It is off until it is turned on, keeps the latest eight and never deletes a file it didn't name.

Identity: species, cards (printings), variants, paintings (shared artwork), images, artists and owned copies are
separate records linked by canonical ids. Nothing is derived from filenames or translated names.

## Data build (Windows, Python stdlib + pyarrow for one step)

```
audit.py             read-only audit -> PocketArchiveWork/audit
fetch_hf_missing.py  range-read only missing pictures from the pinned HF revision
build_catalog.py     snapshot -> catalog.sqlite (+ evidence-based gates); --fixture for CI
build_scanner.py     the scanner's models as Core ML, its index and settings (Linux or macOS)
train_finish.py      the scanner's finish model (normal, holo, reverse holo), from the pack's own pictures
enrich_catalog.py    card text, links, distributions, cameos -> catalog.sqlite
find_artwork.py      where the illustration sits on every card, and whether it can be cut out without a word on it
compute_artwork.py   colours and SigLIP 2 embedding of every artwork, from the illustration alone
scenes.py            one small classifier per scene, taught by the artworks in scene_labels.json; sheets for looking at more
build_artwork.py     scenes, colours, look-alikes, same drawings -> artwork.sqlite, and with --into the catalog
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

A pack that lacks nothing but card pictures (`StagedPack.essential` is empty) can be put to use as it is. Its note, `.pack.json`, keeps the parts
still missing in `needed`. A part added later starts from the installed files, linked into staging, and goes through the same steps.

**Format 3** adds the table `pack_files`: file, sha256, size and part of everything that isn't a card picture (artwork, the
scanner), so those too are reused when unchanged and found missing when not. Formats 1 and 2 still install. Packs built up to 2026-12-31 also
hold set logos; the app installs those files with the rest and never reads them.

The catalog folder is excluded from iCloud backup. The app works without a pack: Collection, Binders, Lists and
Profile need no catalog. Catalog sections stay hidden until a pack is installed.

## App structure

- `App/` AppModel (catalog, gates, scope, navigation paths, launch arguments).
- `Shell/` RootView: a floating tab bar over the pages. Every tab stays alive, and `barInset` tells each page how much room
  the bar needs. `Screen` lists the pages reached with one of the user's own records; `Route` lists the ones that can be deep-linked.
  Such records are taken out with `AppModel.remove`, and their pages stand in a `RecordPage`: it closes when its record is gone, so no page
  that waits behind another one or on another tab reads a record that no longer exists. For lists of records there is `@Kept` in place of
  SwiftData's `@Query`, which can go on handing out deleted ones as empty shells that all have the same id. `AppModel.made` tells what was just made of some cards.
  `CountsCollection` works out what you own and want once, when it changes, and every page reads that (`\.owned`, `\.wanted`, `\.pocketStatus`;
  `Model/Owned.swift`). Only pages that show the copies themselves ask the store for them.
- **What counts as collected** is decided in one place, `Model/Collected.swift`, by version and not by card. A copy names its card and its version
  (`Holding.variantID`), the catalog says which versions a card has (`Catalog/VersionQueries.swift`), and `\.collected` puts the two together: the marks
  on a card's picture, All, Have, Need and Doubles, and every “47 of 48” come from it. Nothing of it is stored, so no page can disagree with
  another, and there is no record per master set.
  - Versions come from the catalog only, in the order the card's page lists them. A card without any documented version counts as one thing.
  - A copy whose version isn't chosen counts as its card's version only if there is just one. Otherwise it is shown as “Version not chosen”,
    counts for none of them, and its record is never changed.
  - **What counts** (`Collection/CountingView.swift`) leaves kinds of versions out of all of it, such as stamped cards. It is a setting, not part of the
    collection: nothing is left out at first, and the copies stay as they are. The raw values of `VersionKind` are saved, so new kinds go to the end.
  - `Design/BubblePlan` (pure) fits the marks of any number of versions onto a picture of any width.
- `Catalog/` SQLite, models, CatalogStore, FeatureGates (all entry points derived here), PackImporter. `Typed`: what is typed into a search
  field. Every word must fit a card's name, set, set code or number, in any order and in the spelling people use; the other lists one can filter
  by name follow the same rules.
- `Scanner/` the card scanner and its screens; which file does what is in `docs/SCANNER_RESEARCH.md`. It covers the whole screen
  (`AppModel.isScanning`) and is opened from Home and the collection, not from a tab. Scanned cards wait in `ScanBasket`
  (Application Support/Scans) until they are added. `ScanSaving` records them all or none, each under the id of its scan, so none is
  counted twice; a scan whose card the catalog doesn't have stays in the basket with its photo.
- `Market/` prices. `PriceService` keeps the newest prices in Application Support/Prices. Once a day, when the app is opened or come
  back to, `AppModel.renewPrices` asks for those of every set in the collection, 64 sets to a request.
- `Import/` a collection exported from Collectr: `CollectrFile` reads the file, `CollectrMatcher` finds each row's card and `CollectrVersion` its version
  (both say so when they can't be certain), `CollectrPlan` works out what isn't here yet and saves it, `CollectrView` shows it all first.
- `Explore/` (Home; the species; `MasterSetsView`, every
  Pokémon's versions counted in SQL without a binder for each), `Collection/`, `Lists/` (lists and the wishlist; `Model/WishMatcher` says which wishes came true), `Profile/`.
- `Card/` the card page and `CardViewer`, the zoom viewer: a `UIScrollView` with one finished bitmap (`docs/VIEWER.md`).
- The Portfolios tab (`PortfoliosHome`; its tab is still called `binders` in the code) holds all your cards, your portfolios and the binders. `CollectionHome`
  shows all cards or one portfolio: `CollectionBrowser` to look through them (`CardShelves` sorts them onto shelves), a grid or list, and figures.
  `Appraisal` keeps what each version you own sells for, for values and for the three most expensive cards on a portfolio.
- Connecting cards: `pipeline/connections/` has the researched list with a decision for every record, `pipeline/build_connections.py` checks it and writes
  `Resources/connections.json` and `docs/CONNECTING_CARDS.md`. `Catalog/Connections.swift` shows only groups whose every card is in the installed catalog.
  A `connections.json` inside a catalog folder is used instead; the demo pack has one.
- `Collection/Memories`: a line, a day and a photo for a copy, shown on the card's page.
- `Binder/BinderLook`: covers with a color and a sticker, corners that wear off in a year, the page turn, and the stamp on a page's first completion.
- `Discover/` artwork by scene and color (`Gallery`), the blind gallery (`BlindRound` is pure) and saved picks.
- `Binder/` pure and unit-tested: `BinderEngine` (pages, pockets, tray), `Spread` (facing pages, color distance, arrangement ideas), `SpreadDraft`
  (a spread being designed; the binder isn't touched until it is saved), `PrintPlanner` (pages onto paper, in millimetres). On top of
  them the editor, `SpreadComposer`, `PrintSetupView` and `InsertPrinter`, which writes the PDF.
- Scanning into a binder: `Scanner/ScanPlan` (pure) says which pocket each scanned copy gets; `ScanIntoBinder` shows it and carries it out.
  Placing a card and recording a copy are separate steps.
- `Design/` the look, in one place:
  - `Theme`: neutral paper and ink with one accent (a starter: Fire, Water or Grass), light/dark, card size. Gold means *collected*, everywhere.
  - `Energy`: the 18 Pokémon types with their colours and symbols; a page takes its light from the card or type on it when “Light from the artwork” is on. It is off at first: color belongs to the cards.
  - `Foil`: finish diagrams, and how far a held card tilts. Nothing is drawn over a card's picture there.
  - `Lettering`: Gill Sans for names and headings (it ships with iOS), Avenir Next for its figures.
  - `Components`: the shared kit (card tiles and grids, panels, progress, chips, filters, empty states).
  - `Wall`: long pages. SwiftUI's lazy stacks guess the height of rows they haven't drawn, and a page whose guesses are wrong moves under
    your finger or isn't where you left it. A wall of cards or artworks has the place of every tile worked out before anything is drawn
    (`WallPlan`); `LongGrid` and `LongPanel` remember the real height of every row they have shown. Only what is near the screen exists.
    Pages and grids use these instead of `LazyVGrid` and `LazyVStack`.
  - Names in full: a name that is too long for its picture takes another line. The wall adds up the widths of its letters beforehand
    (`LetterWidths`, `WallPlan.Caption`), so its rows still stand where they will stay. `fits(_:downTo:)` makes a text smaller only when it is
    too wide; by itself SwiftUI also shrinks one that is a fraction of a point too high. `Lettering.reserving` keeps room for lines with figures.
  - `Page`: the frame of a page: its light, its heading, and the bar that repeats the heading once it has scrolled away. `LightTone` keeps a
    card's colours but limits how strong they get behind text.
  - `ImageLoader`: ImageIO downsampling, 96 MB NSCache, and the slip shown when a card has no picture of its own.
  - `OnlinePictures` (in `Catalog/`): every card picture is read through it. The pack comes first, then what was loaded before, then CardCorpus'
    server: 480 px for small sizes, 960 px for large ones, six at a time, the same one never twice at once. A view that is gone takes its request
    with it. Trouble is waited out for all pictures together, 20 seconds at first and up to ten minutes. `PictureSupply` holds the setting and the
    connection, and tells views that miss a picture when to ask again. Set logos come through it too, always from the server and never from the
    app or a pack. `WithLogos` (in `Explore/EraViews.swift`) lays a tile or a heading out with its logo, or with the set's code and name.

  - `Online` (in `App/`): the only way to the net. The two servers, a connection without cookies, disk cache or redirects elsewhere, the switches of a
    build (`ENABLE_PRICES`, `ENABLE_CARD_IMAGES`; `OnlinePrices`, `OnlinePictures` in Info.plist) and what was answered to `OnlineQuestion`. `AppModel.gates` closes the prices until then.
  - `Eraser` (in `Model/`): takes out every record, file and setting. Meanwhile `ErasingView` stands in place of all pages, because none may read a
    record that isn't there any more.
  - `Notices` (in `Profile/`): the licences page, from `Resources/notices.json`, which `scripts/rights.py --write` makes from `compliance/rights.json`.

## Launch arguments (UI tests)

`-uiTesting` (in-memory user store + bundled fixture + fixture banner), `-openCard <card id>`, `-openSet <set id>`,
`-openRoute <route>`, for example `binders`, `wishlist`, `dataStatus`, `species:25`, `gallery:beach,blue`, `blind:`, `picks` (all in `Route`, `Catalog/FeatureGates.swift`); debug builds also know `settings:pictures`, `settings:privacy`, `settings:licenses` and `settings:backup`.
Routes into closed sections are ignored.

Debug builds only: `-demoCatalog <folder>` opens a folder made by `scripts/make_demo_pack.py` (fixture data with generated
pictures, in-memory user store), and `-demoCollection` fills it with made-up copies, binders and lists. For screenshots.
`-withoutPrices` (debug builds) shows the app as a build without prices does. `-demoAsk` asks whether prices and pictures may be loaded, which such runs otherwise take as answered; they never ask a server for pictures. `-patient` keeps a message with “Open” or “Undo” for a minute instead of 8 seconds, for a test that taps it on a busy Mac. `-keepData` leaves the user store as the last launch left it. `-demoScan` opens the scanner on drawn cards with a stand-in for the camera and the models; it also works with `-uiTesting`.

## Not built yet

Supabase accounts and sync.
