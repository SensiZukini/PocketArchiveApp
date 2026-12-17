# Data provenance

| Data | Source | Revision / date | Licence | Where it lives |
|---|---|---|---|---|
| Sets, cards, variants, artists, paintings (shared artwork), pieces, species names/types/families | CardCorpus `pokemon-card-dataset` v1 | v2.0.0, fetched 2026-12-16, snapshot sha256 `5a86f1dc…6706` | CC BY 4.0 (credit "CardCorpus", cardcorpus.com) | Local cache → `catalog.sqlite` in the asset pack |
| Card pictures (480 px) | `img.cardcorpus.com/s1/480/{id}.avif` | Downloaded before this rebuild by `download_pokemon_images.py` | **No licence granted.** © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists | Local only; asset pack only |
| Card pictures (960 px), the gap | HF `cardcorpus/pokemon-card-pictures` | revision `c07ff034cc322b7e01d2568e4566ab1bc008d538` (dataset release 2026-11-27) | Pictures: no licence granted (dataset notice); ids/metadata CC BY 4.0 | Local only; asset pack only |
| 38 pictures absent from that HF revision | `img.cardcorpus.com/s1/960/{id}.avif`, singly | 2026-12-16 | As above | Local only |
| Species height, weight, evolves-from | PokéAPI `data/v2/csv` | commit `8ad64654` | BSD 3-Clause (data) | Local cache → `catalog.sqlite` |
| Species official artwork PNGs | PokéAPI sprites (pre-existing download in `PokemonAssets/`) | pre-existing | Artwork © Nintendo/Creatures/GAME FREAK | Asset pack only |
| Japanese card pages | pokemon-card.com | n/a | Reference search links only, nothing fetched | Link in app |

## Identity rules

- Card id = CardCorpus set id + `/` + card id (`english/base-set/4`), the same format as the CardCorpus scanner's `print`.
- Images are keyed by the source's picture id. A card shows a picture only if the source's `picture.front.of` names a variant of that same card.
  A variant shows a picture only if its own `picture.front` exists and does not borrow (`of`) another variant.
- English names for Japanese cards come from CardCorpus `englishName`. No machine translation.
- Digital cards are excluded by set `type` metadata, never by keyword.

## What is not in the public repo

No card pictures, no catalog database, no asset pack, no model weights, no user data. `scripts/check_repo.py`
(CI + pre-push hook) blocks `.avif`, `.papack`, `.parquet`, `.safetensors`, `.onnx`, model files, oversized files and
likely secrets. The only data file committed is the small fixture catalog (metadata of 5 sets, CC BY 4.0, no images).
