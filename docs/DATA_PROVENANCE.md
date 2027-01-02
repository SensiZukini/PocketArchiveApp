# Data provenance

| Data | Source | Revision / date | Licence | Where it lives |
|---|---|---|---|---|
| Sets, cards, variants, artists, paintings (shared artwork), pieces, species names/types/families | CardCorpus `pokemon-card-dataset` v1 | v2.0.0, fetched 2026-12-16, snapshot sha256 `5a86f1dc…6706` | CC BY 4.0 (credit "CardCorpus", cardcorpus.com) | Local cache → `catalog.sqlite` in the asset pack |
| Card pictures (480 px), first pack only | `img.cardcorpus.com/s1/480/{id}.avif` | Downloaded before this rebuild by `download_pokemon_images.py` | **No licence granted.** © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists | Local only; asset pack only |
| Card pictures (960 px): the gap in the first pack, all 64,343 it holds since the 2026-12-23 pack | HF `cardcorpus/pokemon-card-pictures` | revision `c07ff034cc322b7e01d2568e4566ab1bc008d538` (dataset release 2026-11-27) | Pictures: no licence granted (dataset notice); ids/metadata CC BY 4.0 | Local only; asset pack only |
| 171 pictures newer than that HF revision (38 in the first pack) | `img.cardcorpus.com/s1/960/{id}.avif`, singly | 2026-12-23 | As above | Local only |
| The 2026-12-23 pack's cards, variants, links, printed card text, set logo ids | CardCorpus `pokemon-card-dataset` | tag `2026-12-22.2` | CC BY 4.0 for the data; the words on the cards are © their owners | Asset pack only; the fixture and the demo use made-up text |
| Cameos | TCGdex `cards-database` | commit `ec9cef5d` | MIT | Asset pack only |
| Set logos (960 px) | `img.cardcorpus.com/s1/960/{id}.avif`, one by one, by the app itself while someone browses. The ids are in the catalog | Whenever a set or era is shown for the first time | No licence granted, as for card pictures | That phone only, with its other loaded pictures. In no pack built after 2026-12-31, and never in the repository, the app or a release |
| Card pictures a phone's pack doesn't have (480 or 960 px) | `img.cardcorpus.com/s1/{480,960}/{id}.avif`, one by one, by the app itself while someone browses (`OnlinePictures.swift`) | Whenever a page shows one. A 960 px picture is only kept if its sha256 is the one in the installed catalog | As above | That phone only: `Application Support/Pictures`, left out of backups |
| Scenes, look-alikes, colours, crops and which pictures are the same drawing | Computed from the card pictures by `pipeline/find_artwork.py`, `compute_artwork.py`, `scenes.py`, `build_artwork.py`, with SigLIP 2 (`timm/vit_so400m_patch16_siglip_256.v2_webli`) and the PP-OCRv4 text detector (`SWHL/RapidOCR`) | 2026-12-24 | Both models Apache-2.0 | `PocketArchive/Resources/artwork.sqlite`: ids and numbers, no pictures |
| What each scene was taught with | Pictures looked at one by one by Claude, an AI model, not by a person | 2026-12-24 | n/a | `pipeline/scene_labels.json`: ids only |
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
likely secrets. The data files committed are:

- the small fixture catalog (metadata of 5 sets, CC BY 4.0, no images);
- `artwork.sqlite`, `scene_labels.json` and `scene_words.npz` (what the illustrations show, as ids and numbers);
- `PocketArchiveTests/Fixtures/build47.store`, a made-up collection saved by app build 47, for the update test.
