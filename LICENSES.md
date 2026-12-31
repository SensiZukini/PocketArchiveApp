# Licences and credits

The texts of the licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and in the app under Settings → Licenses. Which file and which server belongs to
what is listed in [compliance/rights.json](compliance/rights.json) and checked before every build.

- **App source code**: MIT (see `LICENSE`). The licence covers this project's own code and nothing else: no card picture, name, logo or printed card text, no data of others named below, and nothing the app loads from a server while it runs.
- **CardCorpus dataset** (cards, sets, ids, relationships): CC BY 4.0, © 2026 The CardCorpus Authors. Credit: "Card data from CardCorpus (cardcorpus.com)". The fixture catalog in this repo is a subset of that data.
- **Card pictures and set logos**: © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the illustrators. CardCorpus grants no licence to them. They are not in this repository or in any GitHub release. They exist only in the owner's locally built asset pack (pictures only), for personal use on their own device, and in what the app loads one by one from CardCorpus' picture server while someone browses, onto that phone only.
- **PokéAPI data** (height, weight, evolution): BSD 3-Clause. Species artwork is © Nintendo/Creatures/GAME FREAK and is kept out of the repo.
- **TCGdex** (cameo data): MIT.
- **Prices**: fetched at run time from prices.cardcorpus.com (TCGplayer and Cardmarket figures) and kept on the phone until they are renewed, in builds that show prices (builds of `main` don't for now). They are not stored in the repo or the pack.
- **SigLIP 2** (`timm/vit_so400m_patch16_siglip_256.v2_webli`), used offline to compute similar artworks and scenes: Apache-2.0. The model weights are not bundled.
- **CardCorpus Scanner** (`github.com/cardcorpus/pokemon-card-scanner`, Apache-2.0): the app's scanner is a Swift port of it, and the files say so. Its models are converted to Core ML and exist only in the owner's locally built pack, under `scanner/`: the matcher (a DINOv3 ViT-S/16 fine-tune) under the DINOv3 License, which allows changes and redistribution provided its text goes along, and the others under Apache-2.0. The pack carries both licences, LICENSE.md and NOTICE ("Built with DINOv3"). The reference index (fingerprints, not pictures) is CC BY 4.0, © The CardCorpus Authors. Nothing of it is in the repo or any release; CI downloads it for one test and keeps only the log. Review: `docs/SCANNER_RESEARCH.md`.
- **Finish model** (normal, holo or reverse holo): trained for this app by `pipeline/train_finish.py` on the CardCorpus reference pictures, starting from timm's `resnet10t.c3_in1k` (Ross Wightman, Apache-2.0). Its weights exist only in the owner's pack. The public test photos used to measure it (CC BY-NC) were not trained on.

Pocket Archive is an unofficial, fan-made collection tracker and is not produced, endorsed, supported, or affiliated with Nintendo, Game Freak, Creatures Inc., or The Pokémon Company International. All card names, characters, and imagery are trademarks and copyrights of their respective owners.
