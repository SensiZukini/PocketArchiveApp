# Feature verification and release gates

Gates are stored in the catalog's `gates` table, written by `pipeline/build_catalog.py` from evidence. Every
gate defaults to closed. A fixture catalog never opens a release gate (`FeatureGates`, unit-tested). When a gate
is closed, its tab, Home row, binder template, list type and deep-link route are removed (`AppTab.visible`,
`ExploreEntry.visible`, `BinderTemplate.visible`, `Route.allowed`; see `GateTests`).

## Catalog-dependent sections

| Section | Gate | Status (production pack 2026-12-24) | Evidence / reason |
|---|---|---|---|
| Core EN+JA catalog | `catalog` | **Open** | All 53,855 cards and 83,001 variants of CardCorpus `2026-12-23`; 0 published exact pictures missing, all 960 px. 53,723 cards have a picture. 132 have none: for 55 nobody publishes one, for 77 there is only one of the same artwork in another set, which the app doesn't pass off as the card. No card, variant or set id of the packs before is gone, so saved copies keep their cards |
| Pokédex (1,025 species) | `pokedex` | **Open** | 1,025 species, 1,025 official artworks, height/weight for all from PokéAPI |
| Official set/series logos | `set_logos` | **Open** | Every logo and symbol CardCorpus publishes for EN/JA sets is in the pack (0 missing); sets without one show their name |
| Eras and their logos | `set_logos` | **Open** | 15 English and 16 Japanese eras as CardCorpus groups them; together they hold all 775 sets once. The source has no separate era logos, so an era shows the official logo with its name on it, or that of the set (or twin sets) that opened it (`EraBook.swift`), from the pack; no artwork is made. All 615 logos were looked at on 2026-12-23; the source has the pair Mega Brave / Mega Symphonia (Japanese) swapped and the app puts them right. 160 sets (130 English, 30 Japanese) have no logo in the source and show their symbol or name |
| Artist directory | `artists` | **Open** | 493 CardCorpus artists, each with every credited card; artist and illustration master-set binders |
| Cameo collections | `cameos` | **Open** | TCGdex cameo data on 1,218 cards, carried to every print of the same artwork (3,375 cards). Only community-documented cameos |
| Connecting cards | `connecting_art` | **Open** | CardCorpus piece groups (LEGEND, V-UNION and others); every group complete |
| Card family trees | `family_tree` | **Open** | 76,603 reprint, counterpart and parallel links from CardCorpus paintings |
| Card history museum | `history_museum` | **Open** | Timeline by release year (all 775 sets dated), 2,297 distributions, curated exhibits, error cards |
| Market explorer / prices | `prices` | **Open** | Live from prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR), with the date of each price and a 30-day history chart. The app renews the prices of the user's cards by itself when it is opened and they are over 20 hours old (`PriceRenewalTests`), and keeps the last ones offline. On 2026-12-24 the app's reader took the live answers for 64 sets in one request, and gave the same price for all 307 versions of Base Set from both kinds of answer. TCGplayer's market price is worked out from recent sales; eBay has no open feed of sold listings, so the app links to them. Nothing shown when there's no price. **Not yet tested on a device** |
| Printed card text | table `card_text` | Shown where present | 51,959 cards (25,325 English, 26,634 Japanese); most Japanese cards also show the text of their English print. Every row was read back with the app's own field types. Japanese text comes from card lists the source hasn't checked against pictures, and the app says so. Not in the public fixture |
| Color browsing | `palette_search` | **Open** | 16 colors measured on the illustration alone, so the frame, the Pokémon's type and printed words don't count. An artwork stands once, its printings one tap further; Energy cards are there behind a switch of their own. All @ARTS@ artworks have their colors |
| Similar artwork | `visual_similarity` | **Open** | SigLIP 2 (so400m, patch 16, 256 px) embeddings of the illustration, plus its colors. Up to 12 per artwork, never another print of the same drawing, at most 3 of one Pokémon, no Energy cards among the others |
| Artwork explorer (scenes) | `artwork_explorer` | **Open, 48 scenes** | Places, sky and weather, what is going on, how it is made. One classifier per scene (`pipeline/scenes.py`) learned from pictures that Claude looked at one by one on 2026-12-24; no second person did. In 35 scenes every picture shown as sure was looked at and fits. In the other 13 (forest, meadow, flowers, underwater, friends, flying, swimming, battle, spooky, flat colors, clay, 3D, prism) only part of them was. There, 198 pictures nobody had seen were picked from all over the lists: 180 clearly right, 17 arguable, 1 wrong. That is 83 to 97% per scene, and the app says so on the scene's page. Weaker matches are kept apart as "may fit" |
| Artwork alone, without the card | with the three above | **Open** | @CROPS@ of 53,723 card pictures have a clean crop of the illustration (`pipeline/find_artwork.py`). Cards without one (Energy symbols, halves of LEGEND cards, sideways BREAK cards, pictures under print) show the whole card, and the blind gallery leaves them out. No picture is made or completed |
| Card scanner | `scanner` | **Open** | CardCorpus Scanner v1.2.5 with its models converted to Core ML. The app's own code names the exact printing first on 97.2% of 1,290 labelled photos of real cards, the reference program on 97.3% (`docs/SCANNER_RESEARCH.md`; run on Linux). The Core ML models themselves run in the CI job `scanner`. It tells normal, holo and reverse holo apart with a model of the app's own: 95.9% right on 514 labelled phone photos from one look each, 88% of the reverse holos (0% before); when it can't tell, it asks. Ball patterns are trained but not measured, promo stamps are not read. Tried by the owner on their iPhone with preview 42 on 2026-12-24: single cards right within 3 to 5 seconds, also cards with the same artwork and different numbers; no freezing, no noticeable heat. A first impression, not a count |

## User-owned features (not catalog sections; must work fully)

| Feature | Implemented | Verified by |
|---|---|---|
| Holdings (variant, condition, qty, grading, purchase, seller, storage, notes) | Yes | UI test adds a holding (simulator) |
| Wishlist (exact printing/variant or any printing of artwork; offer-only fulfilment) | Yes | `WishMatcher` logic; UI screenshots |
| Binder Studio engine (3 modes, 16 layouts, tray, locks, swap/insert, move, undo/redo, mode preview) | Yes | `BinderEngineTests` |
| Binder editor UI (drag + tap-to-place, context menu, legend) | Yes | `BinderFlowTests` through the app; screenshots |
| Print / PDF at actual size, split / larger paper / bannered scaled overview, packing, checklist, calibration page; nothing is shrunk unless asked, and then it says so | Yes | `PrintPlannerTests`; `PrintPDFTests` measure pockets, cut marks and the calibration page in the finished PDF (within 0.15 mm). **Not printed on paper** |
| Lists (manual, species, illustrator, language, master set) | Yes | Screenshot |
| Backup export / restore (pre-restore backup first) | Yes | `BackupTests`: everything comes back, and files of older builds are still read |
| Asset-pack import (free space, per-file sha256, resume, atomic swap) | Yes | `PackFormatTests`, `PackInstallTests` (through the app) and Python round trip. The owner updated their iPhone with parts of the 2026-12-24 pack through preview 42 |
| Packs in parts (any order, reuse of pictures already installed, damaged part, discard, no second pack over a half-installed one) | Yes | `PackPartsTests`, and `PackInstallTests` through the app on a simulator |
| Scan many cards, look them over, add them to the collection | Yes | `ScanTrackerTests`, `ScanBasketTests`, `ScanVersionTests`; UI test scans, corrects and adds (drawn cards and a stand-in for the models) |
| Scan into a binder: destination in the scanner or from the open page, pocket for each card, doubles, full binders, one undo; the collection changes only by a switch that is off every time | Yes | `ScanPlanTests`, `ScanBasketTests`; `BinderFlowTests.testScanIntoABinder`, `testScannerDestination` |
| Two facing pages as one design: by hand, suggestions around pinned cards, cards from the collection, wishlist, saved artwork, lists or the catalog, review, undo, drafts | Yes | `SpreadTests`; `BinderFlowTests.testNewSpread`, `testSpreadOfABinder`. A suggestion calls artworks connected only where the catalog has them as pieces of one picture |
| Blind gallery: artwork without name, price or rarity; save, skip, step back, reveal; saved artwork in lists and binders | Yes | `ArtworkTests` (one entry per drawing, nothing seen before, only clean crops); `ArtworkFlowTests.testBlindGallery`, `testEverythingIsThereAgain` |
| Close-up viewer | Yes | `ViewerTests` (closest zoom, moving, switching cards, closing and opening again, while the simulator records). Memory measured against the old one: `docs/VIEWER.md`. **The restart of the owner's iPhone could not be made to happen in a simulator, so that it is gone has to be tried there** |
| Data saved by earlier builds | Yes | `PersistenceTests` open a store written by build 47. The CI job `test (update)` installs build 47, fills it, installs this version over it and compares every record: 225 rows, 4,171 values, all kept |
| Accounts / Supabase sync | No | "Setup required" shown; guest mode only |

## Pass/fail summary

- Core catalog, Pokédex and every section above marked **Open**: **PASS** on the production pack built 2026-12-24 (16 parts, 6.1 GB, 76,186 pictures and 2,352 other files). Every file's sha256, its part, and all card, variant, set and picture ids were checked by a separate script; the owner's iPhone took the update. A phone with the pack of 2026-12-23 needs parts 1 to 5 only. One file of 249 MB then adds the finish model and the faster number reader (`build_pack.py --since <the 16 parts> --only-new`); with the 16 parts it makes the whole pack, checked the same way.
- App checks on the iOS simulator in CI: @TESTS@. Screenshots of every page were looked at, also in dark mode and with very large text. On a real iPhone the owner has tried the pack update and the scanner; of this redesign, nothing yet.
- The app's catalog queries were run and timed on the production catalog, on a server: the full artist list, the slowest, takes 0.2 s; browsing by scene and color opens in under 50 ms, a round of the blind gallery in 9 ms, suggestions for two pages in 14 ms. A binder of 400 pages with 3,580 cards is read in 55 ms and written in 30 ms.
