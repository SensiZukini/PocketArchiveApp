# History

Notes from the first builds of the app, oldest first. What is new since then is in the [pull requests](https://github.com/SensiZukini/PocketArchiveApp/pulls?q=is%3Apr).

## 2026-12-17 checkpoint 1

Done:
- Local audit, missing-image fill (HF range reads + 38 single fetches), identity cross-check, production catalog
  and 3.03 GB pack built at `<your data>/PocketArchiveWork/` (outside git).
- App: shell, Explore (search, EN/JA catalogs, set grid, Pokédex, species page, printing explorer, finish guide,
  card-show, about), card detail (variant table, tabs, market searches, compare, report), collection, wishlist,
  lists, Binder Studio (engine + editor + print/PDF), profile/settings/data status/image health/backup, pack importer.
- CI workflows, repo hygiene check, unit and UI tests, docs.

Next actionable steps:
1. Get both workflows green; read build.log and test.log; review screenshots.
2. Scanner: install `cardcorpus-scanner` locally, capture baseline JSON fixtures, assess ONNX Runtime on iOS (licence review of the DINOv3 matcher first).
3. Artists: produce fixed-crop thumbnails for all 493 artists, verify, then open the gate.
4. Saved-filter "check for new cards" in binders, binder artist/cameo/connecting templates (gated).
5. Supabase accounts (optional), with owner-only RLS migrations.

## 2026-12-17 checkpoint 2

Done: discovery sections (artists, cameos, connecting, family trees, museum, palette, similar cards, artwork tags), live prices and history, collection statistics and value, collector card, binder templates for artist, cameo and connecting, and a redesigned UI. The pack was rebuilt with set marks and the enriched tables. Gates are in FEATURE_VERIFICATION.md.

Next:
1. Install the new pack on a real iPhone and check live prices on the device.
2. Scanner: port to iOS (ONNX Runtime/CoreML), ship its index in the pack, validate, then open the gate.
3. Re-review the artwork tags with a stronger model or per-tag prompts to publish more than 3.

## 2026-12-23 checkpoint 3

Done: complete visual redesign of every screen ("the room takes its light from the card", see ARCHITECTURE.md), a demo
catalog with drawn pictures (`scripts/make_demo_pack.py`) and a screenshot tour of about 100 screens on it in CI, builds
and tests on pull requests, preview builds through the `preview` label. The catalog format, the saved-data models and
the backup format did not change.

Then, on the same day: a new bottom bar (Home, Pokédex, Artists, Binders, Profile) with Collection and Lists inside Profile,
and browsing by language → era → set → cards. Eras come from the catalog, per language; eras and sets show official logos
from the installed pack (`EraQueries.swift`, `EraBook.swift`, `EraViews.swift`). No pack rebuild is needed.

Next:
1. Use the redesign on a real iPhone with the full catalog: scrolling speed, haptics, card tilt (no motion sensor in the simulator).
2. The open items of checkpoint 2.

## 2026-12-23 checkpoint 4

Done: a new production pack from CardCorpus `2026-12-22.2`. All 64,514 exact pictures are 960 px (about 50,000 were 480 px),
similar cards and artwork tags were redone with SigLIP 2 (17 tags instead of 3), and 47,073 cards have their printed text
("On the card" on the card page). It comes in 12 numbered parts of at most 419 MB (pack format 2), so it can be sent as
normal files. The app installs the parts in any order, keeps pictures it already has, and swaps catalogs only when all
the parts it needs are in (`PackImporter.swift`, `PackInstaller.swift`). App builds up to preview 31 can't read these parts.

The pack, its pictures and the text stay outside git. To rebuild it: `pipeline/` in the order of ARCHITECTURE.md.

Next:
1. Install the parts on a real iPhone: time per part, free space, memory while scrolling 960 px pictures.
2. The 10 artwork tags that missed 80% need better prompts or a stronger model.
3. The open items of checkpoints 2 and 3 (scanner; trying the redesign on a real iPhone).

## 2026-12-24 checkpoint 5

Done:
- Card scanner: all of CardCorpus Scanner v1.2.5 in Swift and Core ML (`PocketArchive/Scanner/`, `docs/SCANNER_RESEARCH.md`), a
  full-screen camera that takes card after card or a whole binder page, and a review before anything joins the collection. It opens
  from the camera button on Home and from the collection; there is no Scan tab.
- Prices of the user's cards renew by themselves once a day when the app is opened, and are kept for offline use.
- A new production pack from CardCorpus `2026-12-23` with the scanner's files: 256 more cards have a picture, 132 still have none.
  Pack format 3: every part lists all files, so an app that has the pack before needs only the first parts
  (`build_pack.py --since`). App builds up to preview 37 can't read it.

Next:
1. The scanner works on the owner's iPhone (single cards, 3 to 5 seconds each). Still to try there: binder pages, glare, long piles, and
   the daily prices.
2. Prices of eBay sales would need a paid service or eBay's closed Marketplace Insights feed; the app only links to the sold listings.
3. The open items of checkpoint 4, without the scanner.

## 2026-12-24 checkpoint 6

The owner found the scanner right about cards but wrong about reverse holos, which it always took for the usual version.

Done:
- A finish model of the app's own (`pipeline/train_finish.py`): normal, holo, reverse holo, Poké Ball, Master Ball or symbol pattern,
  weighed only among the versions the card has, over several looks. When it can't tell, the app asks, one tap apart.
- The number reader's slow half moved from Core ML to Accelerate, and a card's checks run in parallel.
- Pack updates hold only what is new (`build_pack.py --only-new`): this one is a single file.

Next:
1. The owner tries both on their iPhone: reverse holos in different light, and how long a scan takes now.
2. Ball and symbol patterns have no real test photos yet; their accuracy is not known.
3. The open items of checkpoint 5.

## 2026-12-24 checkpoint 7

The owner likes the look but found the pages jumbled and long, the close-up viewer unstable, and wanted better ways to find artwork
and to design binder pages.

Done:
- One job per page, and what one came for on the first screen: Home, Profile, card page, Collection, Lists, artwork explorer, set, illustrator
  and Pokémon pages, binder page, print. Nothing was taken away; what is needed less often is one tap further, under its own name.
- A new close-up viewer that draws one finished picture instead of several layers at six times the size (`docs/VIEWER.md`).
- What the app knows about illustrations is measured on the picture alone and ships inside the app (`Resources/artwork.sqlite`, ids and numbers
  only): crops, 16 colors, 48 scenes, look-alikes, which cards share a drawing. No new pack is needed. The pipeline: `find_artwork.py`,
  `compute_artwork.py`, `scenes.py`, `build_artwork.py`.
- Blind gallery, two-page composer, scanning into a binder, and a print page that shows the real sheet before anything is made.
- Lists and the wishlist take many cards at once, can be put in order, and become a spread or a binder. The app says which wishes came true.
- Search takes words in any order and spelling, set codes and numbers as printed: “pikachu 151”, “farfetchd”, “OBF 125”, “charizard 6”.
- Lists that ended early without a word are whole: the cards of a finish, releases, the cards a spread is designed from.
- Backups hold everything and restoring doubles nothing. An unfinished spread is only lost when it is discarded.
- Long names are written out: under cards, on set tiles, in lists and in the scanner's version menus. Prices count from the first digit typed.
- Long pages stay where they are: galleries used to slide when their view changed, and lists stood elsewhere after a visit to another tab.
- Tests for old saved data, backups, the finished PDF, and every new flow; the CI runs the parts side by side (`scripts/ui_tests.sh`).

Next:
1. The owner tries it on their iPhone. First the viewer: closest zoom, also while the screen is recorded.
2. Print one calibration page and one binder page and measure them.
3. The open items of checkpoint 6 (reverse holos in different light, ball patterns).

## 2026-12-28 checkpoint 8

The owner likes the redesign and asked for nine changes.

Done:
- "Sets in progress", the latest card and the reminders below it are gone from Home. Progress bars stay where a set or a Pokémon is shown.
- Cards you don't own are in full color everywhere. Only the Pokédex still greys out a Pokémon you have no card of.
- Portfolios is one tab for all your cards, your portfolios and the binders. It replaces Binders below and Collection in Profile. Nothing that
  is saved changed: portfolios, binders, backups and links open as before.
- A new way through your cards: one large card after another, then all of them on shelves by set, Pokémon, illustrator, type or year.
- A portfolio shows its three most expensive cards. Cards without a price come after those with one.
- Connecting cards: 399 groups in eight kinds, from the owner's list of 429 records and nine found besides. Every record has a decision, and 35 wait
  for proof (`docs/CONNECTING_CARDS.md`, `pipeline/connections/`).
- Pictures of LEGEND cards that lie on their side are turned, so both halves are the same size and meet.

Checked on 2026-12-29: the unit tests, and the lists, portfolios, binders, artwork, photos and the full walkthrough on the demo catalog pass on
one version (`29bb507`, preview 102). Its install test found the button for a new pack, but later than the ten seconds it allowed: the first page
of a first start is slow on a Mac that has just begun. It now waits up to thirty. Apple's accessibility audit ran out of time on seven of the
pages it looks at, so those are only partly covered by it.

Not checked: real card pictures inside the app. The halves of Suicune & Entei and of Palkia & Dialga were put together outside it.

## 2026-12-31 checkpoint 9

Pull request 1 was merged, and `main` publishes builds again. The owner chose three changes.

Done:
- Card pictures the pack doesn't have load from CardCorpus while browsing, onto that phone only. There is no server of our own.
- A pack can be used without the parts that hold only card pictures. Of the pack of 2026-12-24 that leaves parts 1, 2 and 5.
- Collectr exports, backups and packs go through the app's own folder first. On some phones the picker hands no file over.
- The bar that sometimes slid under the clock: iOS never did it in a test, so the safeguard is now tested by pushing the bar up on purpose.

A review of the whole app found three things that could cost a collector something. They are fixed:
- Scans join the collection all together or not at all, each once, also when the app is closed in between. A scan whose card the catalog doesn't
  have is no longer dropped: it waits with its photo until the card is found. Copies that differ in version, condition or language have their own rows.
- A restore brings back the very copy that is missing. Before, when two versions of a card were added in the same second and one was gone, it
  could bring back the other one a second time. Everything is read before the first change, so a restore that fails changes nothing.
- A build of `main` is published only after the simulator tests of exactly its files. Build 104 and earlier were published while they ran.

The owner saw a white layer over a card until zooming in. It was the light effect for foil, which lay over the picture as a film. It is gone
from the card's page and the full-screen view; the card still tilts.

The owner then asked for the app to be gone through for what the law, the shops and the licences want of it. What the code could do about it:
- The app asks once, before it loads any price or picture, and says what CardCorpus gets to see. The page **Privacy and data** has the switches, what is
  kept where, and **Erase everything**. Until then the app said that nothing about you was sent. That was wrong: a request for prices names the sets of your cards.
- Requests carry no cookies, leave no copy on the phone's disk by themselves and can't be sent on to another server.
- A page with the licences of the data and code by others. The scanner is based on CardCorpus' code, whose licence asks for a notice that was missing.
- Prices say whose they are, from which day, that they are estimates, and when they are old. Charts can be heard with VoiceOver.
- `compliance/rights.json` lists where everything comes from. Nothing unlisted gets into a build, and no build or preview is published before the owner has
  decided about each server the app asks.
