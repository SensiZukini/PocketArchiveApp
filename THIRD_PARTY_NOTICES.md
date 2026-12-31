# Third-party notices

Made from [compliance/rights.json](compliance/rights.json) by `python3 scripts/rights.py --write`. Don't edit it here. The app shows the same under Settings → Licenses.

## CardCorpus card data

Cards, sets, versions, artists and their ids. Creative Commons Attribution 4.0: [full text](PocketArchive/Resources/Licenses/CC-BY-4.0.txt). [Source](https://cardcorpus.com)

> Card data from CardCorpus (cardcorpus.com), Copyright 2026 The CardCorpus Authors, used under the Creative Commons Attribution 4.0 International license. Pocket Archive uses parts of it, rearranged for this app. CardCorpus doesn't endorse the app.

The catalog in the app has the data of five sets and no pictures. It also holds the PokéAPI and TCGdex data named below. The licence covers the CardCorpus Authors' own work and grants no rights in card pictures or printed card text.

## CardCorpus Scanner

How the scanner works, rewritten in Swift. Apache License 2.0: [full text](PocketArchive/Resources/Licenses/Apache-2.0.txt). [Source](https://github.com/cardcorpus/pokemon-card-scanner)

> Copyright 2026 The CardCorpus Authors
>
> This product includes software developed by The CardCorpus Authors, licensed under the Apache License, Version 2.0.
>
> Pocket Archive's scanner is a rewrite in Swift of the CardCorpus Scanner (github.com/cardcorpus/pokemon-card-scanner). It was changed to run on an iPhone.

The models themselves are not here and not in the app. A catalog pack brings them with their own licences, which the app then shows.

## PokéAPI

Height, weight and evolution of Pokémon. BSD 3-Clause License: [full text](PocketArchive/Resources/Licenses/BSD-3-Clause-PokeAPI.txt). [Source](https://github.com/PokeAPI/pokeapi)

> Copyright (c) 2013–2023 Paul Hallett and PokéAPI contributors. Pokémon and Pokémon character names are trademarks of Nintendo.

In the tables of the catalog that is listed under cardcorpus-data.

## TCGdex

Which other Pokémon a card shows. MIT License: [full text](PocketArchive/Resources/Licenses/MIT-TCGdex.txt). [Source](https://github.com/tcgdex/cards-database)

> Copyright (c) 2021 TCGdex

In the tables of the catalog that is listed under cardcorpus-data.

## Asked while the app runs

| What | Server | When | What the server sees |
|---|---|---|---|
| Market prices | `prices.cardcorpus.com` (CardCorpus) | Once a day the prices of the sets that owned and wished cards are from, and prices and price history of a card that is opened | Set and card ids, the internet address |
| Card pictures and set logos | `img.cardcorpus.com` (CardCorpus) | One picture at a time: a card's, when a page shows one the installed pack lacks, and the logo of a set or era that is shown | Picture ids, the internet address |

Nothing is asked before the person using the app has agreed. Market prices: The figures are TCGplayer's and Cardmarket's. CardCorpus offers them for use in other apps (cardcorpus.com/docs/prices), but its license page names only its dataset and image files, so no licence is known to cover the prices. Card pictures and set logos: CardCorpus lets anyone link to, copy and keep its image files, but can't give permission for what they show (cardcorpus.com/docs/license, read on 2026-12-31). The pictures and logos belong to The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists.

## Not covered by any licence here

Card pictures, set logos, printed card text, and the names and drawings of Pokémon belong to The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists. None of the pictures, logos or printed texts are in this repository or in a published build. The licence of this project covers its own code and nothing of theirs, nor what CardCorpus' servers answer. Card and Pokémon names are used to say which card is meant.

> Pocket Archive is an unofficial, fan-made collection tracker and is not produced, endorsed, supported, or affiliated with Nintendo, Game Freak, Creatures Inc., or The Pokémon Company International. All card names, characters, and imagery are trademarks and copyrights of their respective owners.
