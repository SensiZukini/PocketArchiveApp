# Data audit

Audit of the local source folder (the data folder, never modified) performed 2026-12-16.
Reproduce: `python -I pipeline/audit.py --root <your data>`. The output is written to
`<your data>/PocketArchiveWork/audit/` (outside git). A copy of `summary.json` is in `docs/audit/`.

## Inventory found

| Path | Contents | Notes |
|---|---|---|
| `PokemonStrictWork/cache/` | 779 CardCorpus JSON files (index, `pokemon.json`, 324 EN + 451 JA set files) | Pinned snapshot, see below |
| `cardcorpus_image_metadata/` | 758 JSON files, an older subset of the same cache (lacks the energy sets and `pokemon.json`) | Not used; superseded |
| `pokemon_images_480/images/` | 50,179 AVIF (480 px), all with valid AVIF headers | From `download_pokemon_images.py` |
| `pokemon_images_hf960/images/` | 14,368 AVIF (960 px) | Added by this rebuild, see below |
| `PokemonAssets/PokemonArtwork/` | 1,025 official + 1,025 shiny species PNGs (PokéAPI) | Complete for National Dex 1–1025 |
| `PokemonAssets/PokemonSprites/` | 4,100 sprite PNGs (PokéAPI) | Not used |
| `PokemonAssets/SetLogos`, `SetSymbols` | 615 / 639 images | 296 EN/JA sets have no logo in the source: **logo category excluded**. Packs built up to 2026-12-31 held them, later ones don't |
| `PokemonAssets/BoosterPacks/` | 671 images from third-party GitHub repos | Unverified provenance and licensing: **excluded** |
| `pokemon_master_checklist.txt` | 45,488-line checklist (species-linked cards only) | Reconciliation input only |
| `PokemonStrictVerified/` | Empty | The previous strict script certified nothing |

No download process was running at audit time (last write 21:01).

## Pinned snapshot

- CardCorpus dataset version `2.0.0`, retrieved from `main` on 2026-12-16 (repo head at audit: `250f6230`).
- Snapshot fingerprint (sha256 over every cached JSON path and content): `5a86f1dc7503c48694d825fe4a28057854caf16c12996333e38ddc782aa44706`.
- English catalog: 324 sets, 25,336 cards (matches `index.json` exactly). Japanese: 451 sets, 28,519 cards (exact match).
- Variant totals: EN 45,013 vs 45,029 declared, JA 37,986 vs 37,981. `index.json` counts variants across all languages a catalog carries, so small differences are expected. Recorded, not hidden.
- Digital (Pokémon TCG Pocket) sets in EN/JA catalogs: **0** (checked by set `type` metadata).
- Species: 1,025, exactly National Dex 1–1025.

## Why the original 50k images were not enough

`download_pokemon_images.py` only fetched cards that appear in the checklist, which lists species-linked
cards. Coverage before this rebuild:

| Card type | Exact variant images expected | Present |
|---|---|---|
| Pokémon | 50,310 | 50,278 |
| Trainer | 11,846 | **2** |
| Energy | 2,690 | **0** |

## Gap filled

- 14,330 pictures were read from the CardCorpus Hugging Face dataset `cardcorpus/pokemon-card-pictures`
  at revision `c07ff034cc322b7e01d2568e4566ab1bc008d538`, using HTTP range reads of only the needed
  Parquet row groups (`pipeline/fetch_hf_missing.py`). Every picture's sha256 matched the dataset's own
  column, and every picture's own `(set_id, card_id)` matched a card our snapshot expects for that id
  (14,330 of 14,330, 0 mismatches).
- 39 pictures were absent from that HF revision (it predates our metadata snapshot). 38 were fetched
  one at a time from `img.cardcorpus.com`, which the CardCorpus docs allow for single pictures.
  One (`0b367b593db28292c9cfc7b521f84136`, `english/me-black-star-promos/093`, variant
  `game-on-stamp`) returns HTTP 404 from the source host and is not in the HF copy. It is recorded as
  **source picture unavailable** and shown in the app as "no image published by source".

## Final coverage (catalog build 2026-12-17)

| Measure | Value |
|---|---|
| Exact pictures the source publishes (unique ids) | 64,511 |
| Present locally and verified | **64,511** |
| Cards with an exact image of their own | 53,467 of 53,855 |
| Cards with no picture in source (158) or a picture of another card (230) | 388, shown as "no image published" |
| Variants with their own exact picture | 64,856 of 82,999 |
| Variants with no picture in source | 741 |
| Variants that only reuse a sibling variant's picture | 17,401 (never shown as that variant) |
| Local AVIF files that fail the header check | 0 |
| Local files not referenced by the snapshot | 36 (left in place, unused) |
| Byte-identical files under different ids | 56 groups (kept: different ids, same bytes) |

## Gate definition (decided with the owner 2026-12-16)

The catalog gate passes when every card record of the pinned EN+JA snapshot is present and every exact
picture the pinned source publishes is present and verified locally. Cards and variants with no
source picture show an honest absence; a borrowed sibling picture is never presented as that variant.
A literal 100% exact-image rule could never pass, because the source has no picture for 158 cards and
741 variants. This is a verified inventory of one source snapshot, **not** proof of worldwide completeness.

## Files the previous scripts produced (evidence, not certificates)

- `PokemonStrictWork/verification_report.json`: every section excluded. The catalog was excluded on "1 original
  checklist entries not matched". That check compared against the checklist; this rebuild compares
  against the source inventory itself and reports the result above.
- `pokemon_images_480/download_errors.csv`: the same one 404 picture.
