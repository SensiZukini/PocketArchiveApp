# Feature verification and release gates

Gates are stored in the catalog's `gates` table, written by `pipeline/build_catalog.py` from evidence. Every
gate defaults to closed. A fixture catalog never opens a release gate (`FeatureGates`, unit-tested). When a gate
is closed, its tab, Home row, binder template, list type and deep-link route are removed (`AppTab.visible`,
`ExploreEntry.visible`, `BinderTemplate.visible`, `Route.allowed`; see `GateTests`).

## Catalog-dependent sections

| Section | Gate | Status (production pack 2026-12-23) | Evidence / reason |
|---|---|---|---|
| Core EN+JA catalog | `catalog` | **Open** | All 53,855 cards and 83,001 variants of CardCorpus `2026-12-22.2`; 64,514/64,514 published exact pictures present, all 960 px. No card, variant or set id of the 2026-12-17 pack is gone, so saved copies keep their cards |
| Pokédex (1,025 species) | `pokedex` | **Open** | 1,025 species, 1,025 official artworks, height/weight for all from PokéAPI |
| Official set/series logos | `set_logos` | **Open** | Every logo and symbol CardCorpus publishes for EN/JA sets is in the pack (0 missing); sets without one show their name |
| Eras and their logos | `set_logos` | **Open** | 15 English and 16 Japanese eras as CardCorpus groups them; together they hold all 775 sets once. The source has no separate era logos, so an era shows the official logo with its name on it, or that of the set (or twin sets) that opened it (`EraBook.swift`), from the pack; no artwork is made. All 615 logos were looked at on 2026-12-23; the source has the pair Mega Brave / Mega Symphonia (Japanese) swapped and the app puts them right. 160 sets (130 English, 30 Japanese) have no logo in the source and show their symbol or name |
| Artist directory | `artists` | **Open** | 493 CardCorpus artists, each with every credited card; artist and illustration master-set binders |
| Cameo collections | `cameos` | **Open** | TCGdex cameo data on 1,218 cards, carried to every print of the same artwork (3,375 cards). Only community-documented cameos |
| Connecting cards | `connecting_art` | **Open** | CardCorpus piece groups (LEGEND, V-UNION and others); every group complete |
| Card family trees | `family_tree` | **Open** | 76,595 reprint, counterpart and parallel links from CardCorpus paintings |
| Card history museum | `history_museum` | **Open** | Timeline by release year (all 775 sets dated), 1,929 distributions, curated exhibits, error cards |
| Market explorer / prices | `prices` | **Open** | Live from prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR), with the date of each price and a 30-day history chart. Nothing shown when there's no price. **Not yet tested on a device** |
| Printed card text | table `card_text` | Shown where present | 47,073 cards (25,310 English, 21,749 Japanese); 91% of Japanese cards also show the text of their English print. Every row was read back with the app's own field types. Japanese text comes from card lists the source hasn't checked against pictures, and the app says so. Not in the public fixture |
| Color palette explorer | `palette_search` | **Open** | 5-colour palette for 53,204/53,204 exact pictures, from the local images |
| Visual discovery (similar cards) | `visual_similarity` | **Open** | SigLIP ViT-B-16 embeddings of the illustration crop for 53,467/53,467 cards with an exact picture; the same painting is excluded. Spot check: Base Set Charizard → other Charizard paintings and Charmeleon |
| Artwork explorer (tags) | `artwork_explorer` | **Open, 3 tags** | 27 candidate tags scored by SigLIP. For each, 30 random pictures from its top 150 were checked by hand (`PocketArchiveWork/tag-review/`). Only *underwater* (24/30), *indoors* (24/30) and *CG art* (25/30) reached 80%, so only those are shown. Energy cards are excluded from tagging |
| Card scanner | `scanner` | Closed | CardCorpus scanner models are not yet ported to iOS or validated. Scan tab hidden |

## User-owned features (not catalog sections; must work fully)

| Feature | Implemented | Verified by |
|---|---|---|
| Holdings (variant, condition, qty, grading, purchase, seller, storage, notes) | Yes | UI test adds a holding (simulator) |
| Wishlist (exact printing/variant or any printing of artwork; offer-only fulfilment) | Yes | `WishMatcher` logic; UI screenshots |
| Binder Studio engine (3 modes, 16 layouts, tray, locks, swap/insert, move, undo/redo, mode preview) | Yes | `BinderEngineTests` |
| Binder editor UI (drag + tap-to-place, context menu, legend) | Yes | Screenshot only |
| Print / PDF at actual size, split / larger paper / bannered scaled overview, calibration page | Yes | `PrintPlannerTests`. **Not printed on paper** |
| Lists (manual, species, illustrator, language, master set) | Yes | Screenshot |
| Backup export / restore (pre-restore backup first) | Yes | Not yet automated |
| Asset-pack import (free space, per-file sha256, resume, atomic swap) | Yes | `PackFormatTests`, `PackInstallTests` (through the app) and Python round trip. **The real pack was not yet imported on a device** |
| Packs in parts (any order, reuse of pictures already installed, damaged part, discard, no second pack over a half-installed one) | Yes | `PackPartsTests`, and `PackInstallTests` through the app on a simulator |
| Accounts / Supabase sync | No | "Setup required" shown; guest mode only |

## Pass/fail summary

- Core catalog, Pokédex and every section above marked **Open**: **PASS** on the production pack built 2026-12-17 (3.18 GB, 66,777 entries).
- Withheld: scanner, and the 24 artwork tags that missed 80%.
- App checks: 38 unit tests and 10 UI tests (1 skipped) pass on the iOS simulator in CI. Screenshots were reviewed. None of this was tested on a real iPhone.
