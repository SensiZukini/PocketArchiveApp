# What the app stores and sends

For developers and for anyone who wants to check. It describes the code; it is not a privacy policy. `scripts/rights.py` fails when the app's
code names a server that isn't in [compliance/rights.json](../compliance/rights.json) or goes online past `PocketArchive/App/Online.swift`.

There is no account, no server of this project, no advertising, no analytics, no crash reporting service and no third-party code that runs in the app
besides what [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) names.

## Kept on the iPhone

Everything is in the app's own container, which iOS encrypts on a phone with a passcode. "In the phone's backup" means a backup the owner of the
phone makes to iCloud or a computer.

| What | Where | Until | In the phone's backup |
|---|---|---|---|
| Cards, portfolios, binders, lists, wishlist, picks, what was done when, profile (name, photo), notes, amounts, card photos, reports of a wrong picture | `Application Support/PocketArchive.store` | Deleted one by one, erased, or the app is deleted | Yes |
| A store that couldn't be opened, put aside | `Application Support/PocketArchive-quarantine-…` | Erased, or the app is deleted | Yes |
| Scanned cards that wait, each with a small photo | `Application Support/Scans` | Added, taken off the list, or erased | Yes |
| Unfinished binder spreads | `Application Support/Spreads` | Saved, thrown away, or erased | Yes |
| Prices of sets | `Application Support/Prices` | Renewed, prices switched off, or erased | Yes |
| Loaded card pictures and set logos | `Application Support/Pictures` | Removed under Card pictures, or erased | No |
| Catalog pack and scanner models | `Application Support/Catalog` | Replaced, or the app is deleted | No |
| Backups made in the app: readable JSON. Encrypted while the phone is locked | `Documents/Backups`, and a folder the user chose | Eight weekly ones, others until deleted, or erased with "the backups too" | Yes |
| Files other apps handed over | `Documents/Inbox` | Imported and deleted, or erased | Yes |
| Settings, recent searches, the answer about going online | `UserDefaults` | Changed or erased; the answer about going online stays | Yes |

**Erase everything** (Settings → Privacy and data, `Model/Eraser.swift`) empties all of these but the catalog, the answer about going online and,
if wanted, the backups. It can't reach copies outside the app: chosen backup folders, exports that were shared, and the phone's own backups.
SQLite may leave remains of deleted records in its file until it uses the space again; deleting the app removes the file.

## Sent

Nothing before the question **Load prices and pictures?** is answered with yes. Both can be switched off later, and a build can leave either out
(`ENABLE_PRICES=NO`, `ENABLE_CARD_IMAGES=NO`). Builds of `main` come without prices for now and then ask only about pictures.

| To | When | What it says |
|---|---|---|
| `prices.cardcorpus.com` | Once a day while the app is used | The sets that owned and wished cards are from, up to 64 to a request |
| `prices.cardcorpus.com` | A card is opened | Its set, and the card itself for its price history |
| `img.cardcorpus.com` | A page shows a card whose picture isn't on the phone, or "Load my pictures" is pressed | The picture's id |
| `img.cardcorpus.com` | A page shows a set or an era whose logo isn't on the phone | The logo's id |

Like every web server, CardCorpus also sees the internet address and the time. The requests carry no name, no identifier, no cookies and always the same
`User-Agent` and language. They are encrypted, and a redirect to any other server is refused. How long CardCorpus keeps such requests isn't known.
From the sets and cards asked for, it could tell which cards someone has or likes.

Links to TCGplayer, Cardmarket, eBay, Mercari, Yahoo! Auctions and pokemon-card.com open in the browser when tapped, with the words of the search. None
is an affiliate link.

## Permissions

| Permission | When it is asked for | Without it |
|---|---|---|
| Camera | The scanner is opened | Cards can be added from photos and by search |
| Photos | Never: Apple's picker hands over only the photos chosen | |

Photos are read by models on the phone. The app writes chosen photos anew, without the place and time in them (`ImageSanitizer`). No picture is sent anywhere.
