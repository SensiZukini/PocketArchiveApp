<div align="center">

# Pocket Archive

**A home for your physical Pokémon cards, on your iPhone.**<br>
Scan them, plan your binders, and find cards by what's painted on them. English and Japanese, 1996 to today.

[![Build](https://github.com/SensiZukini/PocketArchiveApp/actions/workflows/build-ipa.yml/badge.svg?branch=main)](https://github.com/SensiZukini/PocketArchiveApp/actions/workflows/build-ipa.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-2f6fdb)](LICENSE)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-1a1630)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Swift%205.10-f05138)

[What it does](#what-it-does) · [Get the app](#get-the-app) · [How it works](#how-it-works) · [Contribute](#contribute)

<img src="docs/images/hero.webp" alt="Five screens of Pocket Archive: the portfolios, a collection to leaf through, the home page, the scanner over a binder page, and the artists" width="100%">

<sub>Real screenshots. The cards in them are placeholders drawn by a script: this repository contains no card pictures.</sub>

</div>

## What it does

<table>
<tr>
<td width="33%" align="center" valign="top"><img src="docs/images/scan.webp" alt="The scanner with nine cards of a binder page recognized" width="230"><br><b>Scan a card, or a whole page</b><br>Names the exact printing, holo or not, and says when it isn't sure.</td>
<td width="33%" align="center" valign="top"><img src="docs/images/composer.webp" alt="Two binder pages being designed, with suggestions below" width="230"><br><b>Design binder pages</b><br>Suggestions by color, and inserts to print for what you still need.</td>
<td width="33%" align="center" valign="top"><img src="docs/images/artwork.webp" alt="Artworks at night in purple" width="230"><br><b>Search the artwork</b><br>Every night scene in purple? By scene, by color, or blind.</td>
</tr>
<tr>
<td align="center" valign="top"><img src="docs/images/versions.webp" alt="All versions of one card, from Unlimited to 1st Edition and Shadowless" width="230"><br><b>Know every version</b><br>1st Edition, Shadowless, stamps, foils: counted one by one.</td>
<td align="center" valign="top"><img src="docs/images/pokedex.webp" alt="All species, with the collected ones marked" width="230"><br><b>Go species by species</b><br>With the master set of every Pokémon counted for you.</td>
<td align="center" valign="top"><img src="docs/images/collection.webp" alt="A collection to leaf through, one large card at a time" width="230"><br><b>Leaf through your cards</b><br>In portfolios of your own, with condition, grades and what you paid. Imports from Collectr.</td>
</tr>
</table>

### What it stands for

- **Your collection stays yours.** There is no account and no tracking. Photos are read on the phone and never leave it. If you allow it, the
  app asks [CardCorpus](https://cardcorpus.com) for card pictures your pack doesn't have and for set logos, and previews also for market prices of your cards' sets.
  CardCorpus then sees which ones, and your internet address, but no name. [All that is stored and sent.](docs/DATA_INVENTORY.md) A backup is one readable JSON file, and the app can make one every week in a folder you choose.
- **It never makes things up.** A missing picture stays missing instead of being replaced by a similar one, a price without a source isn't
  shown, and a scan that isn't certain asks you.
- **It adapts to you.** Buttons and pictures have VoiceOver labels, pages follow your text size and dark mode, and tests check that words stay
  readable on colored backgrounds.

## Get the app

Pocket Archive isn't on the App Store. You need an iPhone with iOS 17 or later and a computer.

1. **App.** Download `PocketArchive-unsigned.ipa` from the newest [release](https://github.com/SensiZukini/PocketArchiveApp/releases) named
   `pocket-archive-build-…` and install it with a sideloading tool such as AltStore or Sideloadly. With a free Apple ID it has to be signed again every 7 days.
2. **Cards.** The app comes without any. You build a catalog pack on your own computer and copy it to the phone:
   [how to build and install one](docs/CATALOG_PACK.md).
3. **Your collection.** Start scanning, or bring it over from Collectr: export it there as a CSV file, save it to
   **On My iPhone → Pocket Archive**, then **Profile → Settings → Import from Collectr**. Your portfolios there become portfolios here. You see what was recognized and where it goes before anything is added.

Just curious? On a Mac you can [run it in the simulator](CONTRIBUTING.md#run-it) with drawn demo cards, without a pack.

## How it works

| Part | How |
|---|---|
| **App** | SwiftUI and SwiftData, no third-party packages. |
| **Scanner** | A Swift port of the open [CardCorpus Scanner](https://github.com/cardcorpus/pokemon-card-scanner): a card finder, a DINOv3 image matcher, a number reader, a language classifier and a picker for look-alike printings, all as Core ML on the phone. A sixth model, trained for this app, tells normal, holo and reverse holo apart. |
| **Catalog** | Read-only SQLite with full-text search in English and Japanese: more than 53,000 cards in 775 sets. A pack is checked file by file and replaces the old one only when everything is right. |
| **Artwork** | Scenes, colors and look-alikes are worked out ahead of time from the illustration alone, with SigLIP 2 and small classifiers. |
| **Builds** | GitHub Actions builds, tests and photographs the app. You don't need a Mac to contribute. |

**Measured, not guessed.** On 1,290 public photos of real cards the scanner names the exact printing 97.2% of the time, and the right card is
among its first five answers 99.5% of the time. [How that was measured, and where it still goes wrong.](docs/SCANNER_RESEARCH.md)

**Tested.** More than 300 automated tests cover everything from card search to a printed page measured to the millimeter, and walk through whole
tasks on a simulated iPhone. [What is tested, and what isn't.](TESTING.md)

## Contribute

Help is very welcome, with or without a Mac, and with or without code. Good places to start:

- **Try it on your iPhone** and [report what looks wrong](https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose). Older and smaller phones are tested least.
- **Help it speak your language.** It knows Japanese cards, but its own words are only in English so far.
- **Teach it scenes.** The artwork search learns from cards somebody has looked at; more examples make it better.
- **Use it with VoiceOver** and tell us where it's awkward.

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to run and test the app. Please also read the short [code of conduct](CODE_OF_CONDUCT.md).

## More to read

[Architecture](ARCHITECTURE.md) · [The scanner](docs/SCANNER_RESEARCH.md) · [Catalog packs](docs/CATALOG_PACK.md) · [Testing](TESTING.md) ·
[What was checked, feature by feature](docs/FEATURE_VERIFICATION.md) · [Where the data comes from](docs/DATA_PROVENANCE.md) · [What is stored and sent](docs/DATA_INVENTORY.md) · [Security](SECURITY.md) · [Data audit](docs/DATA_AUDIT.md) · [History](docs/HISTORY.md)

## License and credits

The code is [MIT licensed](LICENSE). Card data comes from [CardCorpus](https://cardcorpus.com) (CC BY 4.0). All other sources and their terms are
in [LICENSES.md](LICENSES.md), the license texts in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Is something here yours, or a source named wrongly? [Tell us.](https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose)

Pocket Archive is an unofficial, fan-made collection tracker and is not produced, endorsed, supported, or affiliated with Nintendo, Game Freak, Creatures Inc., or The Pokémon Company International. All card names, characters, and imagery are trademarks and copyrights of their respective owners.

The license covers this project's own code. Card pictures and set logos are not part of this repository or its releases.
