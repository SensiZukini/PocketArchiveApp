# Licences and credits

- **App source code**: MIT (see `LICENSE`). The code licence does not cover any card image.
- **CardCorpus dataset** (cards, sets, ids, relationships): CC BY 4.0, © 2026 The CardCorpus Authors. Credit: "Card data from CardCorpus (cardcorpus.com)". The fixture catalog in this repo is a subset of that data.
- **Card pictures**: © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the illustrators. CardCorpus grants no licence to them. They are not in this repository or in any GitHub release. They exist only in the owner's locally built asset pack, for personal use on their own device.
- **PokéAPI data** (height, weight, evolution): BSD 3-Clause. Species artwork is © Nintendo/Creatures/GAME FREAK and is kept out of the repo.
- **TCGdex** (cameo data): MIT.
- **Prices**: fetched live at run time from prices.cardcorpus.com (TCGplayer and Cardmarket figures). They are not stored in the repo or the pack.
- **SigLIP ViT-B-16 (WebLI)**, used offline via open_clip/transformers to compute similarity and tags: Apache-2.0. The model weights are not bundled.
- **CardCorpus scanner** (gated off): the app's Swift port of the matcher is this project's code (MIT). The matcher weights (`matcher.safetensors`, a DINOv3 ViT-S/16 fine-tune) are under the DINOv3 License. That licence allows use, copies and redistribution, provided its text goes with them. The weights are used unchanged and only in the owner's locally built pack, under `scanner/`, together with the DINOv3 License, LICENSE.md and NOTICE ("Built with DINOv3"). The reference index (fingerprints, not pictures) is CC BY 4.0, © The CardCorpus Authors. Nothing of it is in the repo or any release. Review: `docs/SCANNER_RESEARCH.md`.
- Pokémon is a trademark of Nintendo, Creatures and GAME FREAK. This is an unofficial fan project, not affiliated with or endorsed by them.
