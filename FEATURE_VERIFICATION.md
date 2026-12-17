# Feature verification and release gates

Gates are stored in the catalog's `gates` table, written by `pipeline/build_catalog.py` from evidence. Every
gate defaults to closed. A fixture catalog never opens a release gate (`FeatureGates`, unit-tested). When a gate
is closed, its tab, Explore row, binder template, list type and deep-link route are removed (`AppTab.visible`,
`ExploreEntry.visible`, `BinderTemplate.visible`, `Route.allowed`; see `GateTests`).

## Catalog-dependent sections

| Section | Gate | Status (production pack 2026-12-17) | Evidence / reason |
|---|---|---|---|
| Core EN+JA catalog | `catalog` | **Open** | All 53,855 cards of the pinned snapshot; 64,511/64,511 published exact pictures present (DATA_AUDIT.md) |
| Pokédex (1,025 species) | `pokedex` | **Open** | 1,025 species, 1,025 official artworks, height/weight for all from PokéAPI |
| Official set/series logos | `set_logos` | Closed | Source has no logo for 296 EN/JA sets. Text headings used instead |
| Era logos | `era_logos` | Closed | No verified complete official branding |
| Artists directory + thumbnails | `artists` | Closed | 493 canonical artist ids exist, but fixed-crop thumbnails are not produced or verified. Tab hidden |
| Cameos | `cameos` | Closed | No complete verified inventory. Button and route hidden |
| Connecting art | `connecting_art` | Closed | Source lists 34 piece groups. Geometry and completeness not independently verified |
| Scanner | `scanner` | Closed | CardCorpus model not yet converted or validated on iOS. Scan tab hidden |
| Prices / price history | `prices` | Closed | No price source connected. App says "No price for this variant" |
| Artwork explorer, palette search, visual similarity, family tree, history museum | own gates | Closed | Research only |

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
| Asset-pack import (free space, per-file sha256, resume, atomic swap) | Yes | `PackFormatTests` and Python round trip. **Real 3 GB import not yet run on a device** |
| Accounts / Supabase sync | No | "Setup required" shown; guest mode only |

## Pass/fail summary

- Core catalog gate: **PASS** for snapshot `5a86f1dc…`.
- All other catalog sections: **FAIL / withheld**.
