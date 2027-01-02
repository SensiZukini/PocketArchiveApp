# Testing

| Layer | Where | Runs on |
|---|---|---|
| Pipeline (fixture catalog invariants, pack round trip) | `pipeline/test_pipeline.py` | Windows locally and CI (Linux) |
| Loading card pictures and set logos: which one, once, a few at a time, checked, retried later, off and offline; a pack without some of its pictures. The server is always a stand-in: no test asks the real one, because screenshots are public | `PocketArchiveTests/OnlinePicturesTests.swift`, `PackPartsTests`; through the app `PocketArchiveUITests/PictureFlowTests.swift` | iOS Simulator (CI); the first two also run on Linux |
| The bar with the back button stays below the clock, also when something pushes it up | `PocketArchiveTests/BarKeeperTests.swift`, `PocketArchiveUITests/BarTests.swift` | iOS Simulator (CI) |
| Unit: BinderEngine, gates and entry points, fixture catalog, pack format, packs in parts, card text, collector level | `PocketArchiveTests/` | iOS Simulator (CI) |
| Updates: a store written by build 47 opens with everything in it, one made in the test and one that build itself wrote (`Fixtures/build47.store`); backups: everything is in them, restoring brings back the very copy that is missing, doubles nothing, and changes nothing when it fails; files of older builds are read and those of a newer app refused; the weekly one: when it is due, which files it clears away, a folder that can't be reached | `PocketArchiveTests/PersistenceTests.swift` | iOS Simulator (CI) |
| Records on pages: nothing that was deleted, by the app or elsewhere; no copy without a card; empty entries go only when asked to, after a backup, and can come back; entries that share an id each have their own place | `PocketArchiveTests/KeptTests.swift`, `PageWidthTests.swift` | iOS Simulator (CI) |
| Finding cards: words in any order and spelling, by name, set, set code and number, the best answers first; names in every other list | `PocketArchiveTests/SearchTests.swift` | iOS Simulator (CI); also builds on Linux |
| Whole lists: every card of a finish, every release and what is known of it, everything paid, whatever its length | `PocketArchiveTests/WholeListTests.swift` | iOS Simulator (CI); also builds on Linux |
| Lists and wishes: which wishes came true, what a wishlist binder lacks, the order of a list, currencies | `PocketArchiveTests/WishTests.swift` | iOS Simulator (CI); also builds on Linux |
| Connecting cards: every researched record has a decision, every card exists, building twice gives the same | `pipeline/test_connections.py` | anywhere |
| Connecting cards in the app: languages, search, filters, how pictures meet, binder pages; a LEGEND half lying on its side | `PocketArchiveTests/ConnectionTests.swift` | iOS Simulator (CI) |
| Your cards on shelves, and the most expensive ones | `PocketArchiveTests/ConnectionTests.swift` (`CollectionBrowserTests`) | iOS Simulator (CI) |
| Printing: how pages are laid on paper, and what doesn't fit | `PocketArchiveTests/PrintPlannerTests.swift` | iOS Simulator (CI); also builds on Linux |
| Printing: the finished PDF, measured: paper size, cards of 63 × 88 mm, calibration sheet, the words on an overview | `PocketArchiveTests/PrintPDFTests.swift` | iOS Simulator (CI) |
| Discovery: scenes, colors, order, one entry per artwork, blind rounds | `PocketArchiveTests/ArtworkTests.swift` | iOS Simulator (CI); also builds on Linux |
| Composer: spreads, suggestions, pins, undo, drafts, saving | `PocketArchiveTests/SpreadTests.swift` | iOS Simulator (CI); also builds on Linux |
| Text on the light at the top of a page: at least 4.5 to 1 for quiet text and 3 to 1 for colored words, on any card and paper | `PocketArchiveTests/LightToneTests.swift` | iOS Simulator (CI); also builds on Linux |
| Long pages: where every tile of a wall stands, which ones are near the screen, the remembered heights of rows | `PocketArchiveTests/WallPlanTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: which pocket a scanned card gets, duplicates, full binders | `PocketArchiveTests/ScanPlanTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: following cards in the live picture, taking each once | `PocketArchiveTests/ScanTrackerTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: the cards waiting, for the collection and for each binder; outlines on screen | `PocketArchiveTests/ScanBasketTests.swift` | iOS Simulator (CI) |
| Scanner: saving. A failed save adds nothing and keeps every scan, trying again counts none twice, neither does closing the app in between, a card the catalog doesn't have waits; the same for a binder and its undo | `PocketArchiveTests/ScanSavingTests.swift` | iOS Simulator (CI) |
| Scanner: which of a card's versions its finish points to, and when to ask | `PocketArchiveTests/ScanVersionTests.swift` | iOS Simulator (CI); also builds on Linux |
| Scanner: the real Core ML models on 48 labelled cards, as photos and live | `tools/scanner-check/ScannerModelsTests.swift`, `mac-tests.sh` | Straight on a Mac (CI job `scanner`, label `scanner`) |
| Scanner: each model answers in the app as it does in PyTorch (the finish model with stand-in weights; the real ones are only in the pack) | `testEachModelAnswersAsPyTorchDoes`, `tools/scanner-check/expected.py` | the same job |
| Scanner: accuracy on labelled photos of real cards with the app's own code | `tools/scanner-check/` | Linux or macOS, by hand; results in `docs/SCANNER_RESEARCH.md` |
| Prices: once a day, many sets to a request, offline | `PocketArchiveTests/PriceRenewalTests.swift` | iOS Simulator (CI) |
| Installing a pack through the app: a whole one, then a newer one in parts, used without the part that holds only a picture, which is added afterwards | `PocketArchiveUITests/PackInstallTests.swift`, `scripts/make_ci_packs.py` | iOS Simulator (CI `checks` job) |
| UI screenshot tour | `PocketArchiveUITests/ScreenshotTour.swift` | iOS Simulator (CI) |
| Screenshots with artwork: every main screen with generated card pictures and a made-up collection | `PocketArchiveUITests/DemoTour.swift`, `scripts/make_demo_pack.py` | iOS Simulator (CI part `photos`), with the app built optimised like the one for the phone |
| Whole tasks: composing a spread and saving it, printing it, scanning into a binder | `PocketArchiveUITests/BinderFlowTests.swift` | iOS Simulator (CI part `binders`) |
| What counts as collected: every version on its own, All, Have, Need and Doubles, percentages, left-out kinds, copies without a version, the same figures on Pokémon, illustrator and set pages, and marks for any number of versions | `PocketArchiveTests/CollectedTests.swift` (cards made up for it, among them Absol 1/97 of EX Dragon with two versions) | iOS Simulator (CI); also builds on Linux |
| Whole tasks: one of two versions is yours and the other is found, added and gone from Need; master sets of every Pokémon and binders for them, a cover, a memory, the weekly backup | `PocketArchiveUITests/OwnTouchTests.swift` | iOS Simulator (CI part `lists`) |
| Covers wear off, a finished page is celebrated once | `PocketArchiveTests/BinderLookTests.swift` | iOS Simulator (CI) |
| The question that comes right after a copy was added keeps its buttons while the page behind it is drawn again | `PocketArchiveTests/QuestionTests.swift` | iOS Simulator (CI) |
| Whole tasks: a list from its name to a binder, the wishlist and a wish that came true, pages of records that were taken out elsewhere | `PocketArchiveUITests/ListFlowTests.swift` | iOS Simulator (CI part `lists`) |
| Speed: a walk through 60 pages with a catalog of full size (52,000 cards) and a collection of 3,000 copies, next to the same walk with a small one. Prints how long the app didn't answer on each page | `PocketArchive/App/SpeedTour.swift` (debug builds only), `scripts/speed_tour.sh`, `scripts/make_big_catalog.py` | iOS Simulator (CI part `walk`, optimised build) |
| Apple's accessibility audit on 23 pages at the usual and at a very large text size. It writes a list of cut words, small targets, missing names and weak contrast into the log and doesn't fail by itself: the list needs a person. [What is there and what is missing](docs/ACCESSIBILITY.md) | `PocketArchiveUITests/AuditTests.swift` | iOS Simulator (CI part `walk`) |
| Names in the fonts they are drawn in: as many lines as a wall planned for, never cut or shrunk while there is room | `PocketArchiveTests/NameWidthTests.swift` | iOS Simulator (CI) |
| Prices as people type them, in different countries' signs, and back | `PocketArchiveTests/MoneyTests.swift` | iOS Simulator (CI); also builds on Linux |
| Pages open at their top, stay there while their rows change, and are where they were left after opening something or another tab (to one point, on nine pages; a search also keeps its words and no keyboard comes up) | `PocketArchiveUITests/PageTopTests.swift` | iOS Simulator (CI part `artwork`) |
| Whole tasks: the blind gallery, browsing by scene and color, the card page, coming back to a page, dark mode, large text | `PocketArchiveUITests/ArtworkFlowTests.swift` | iOS Simulator (CI part `artwork`) |
| The zoom viewer: as close as it goes, again and again, other cards, closing and reopening, while the screen is recorded; and the same colors on the card's page, at rest and close up | `PocketArchiveUITests/ViewerTests.swift`, `docs/VIEWER.md` | iOS Simulator (CI part `artwork`) |
| What a push runs, what lets a build of `main` be published, and which releases stay | `pipeline/test_ci.py` | CI (Linux) |
| Going online: only two servers, encrypted, no cookies or redirects elsewhere, nothing before a yes, builds without a source | `PocketArchiveTests/PrivacyTests.swift` (`OnlineTests`) | iOS Simulator (CI); also builds on Linux |
| What a price is said to be: whose, from which day, an estimate, how old; charts in words for VoiceOver | `PocketArchiveTests/PrivacyTests.swift` (`PriceNoteTests`) | iOS Simulator (CI); also builds on Linux |
| Erasing: every kind of record, every personal file and setting, and nothing else | `PocketArchiveTests/PrivacyTests.swift` (`EraserTests`), `PocketArchiveUITests/PrivacyFlowTests.swift` | iOS Simulator (CI) |
| Whole tasks: the question before anything is loaded and taking the answer back, a build without prices, the pages on privacy and licences, erasing everything and starting again | `PocketArchiveUITests/PrivacyFlowTests.swift` | iOS Simulator (CI part `binders`) |
| Origins: every file, licence, server and system part is listed, Apple's privacy manifest matches the code, the built app holds nothing else, and neither a release nor a preview is published while a server has no yes for it | `scripts/rights.py`, `pipeline/test_rights.py` | CI (Linux; the built app on a Mac) |
| Repo hygiene | `scripts/check_repo.py` | CI and pre-push hook |
| Python lint (pyflakes) | `pipeline/`, `scripts/` | CI (Build unsigned IPA) |

Tests fail the workflow, and nothing of `main` is published before every part has passed for exactly its files. The app is built once and the demo catalog drawn once for all parts; which parts a push runs is in
[CONTRIBUTING.md](CONTRIBUTING.md#how-builds-work). Logs and screenshots are uploaded even on failure. `scripts/ui_tests.sh` starts them; when a simulator
hangs or does not answer before the first test, it tries once more, and never after a test has begun; when a test has nothing to report for 45 seconds, it keeps what the app was doing (`standstill-….txt`, with the pictures). The lines `SCANNER_PHOTOS` and `SCANNER_LIVE` in the scanner job's log also give the time per page and per frame (optimised build, on the Intel Mac on its processor only).

## What is NOT tested

- The weekly backup into a folder in iCloud Drive: the simulator has none. Tested are the app's own folder and a chosen one that can't be opened. Whether iOS hands a folder to a sideloaded app shows only on a phone.
- What CardCorpus' servers keep of a request. Nobody here can see that.
- That erased records can't be brought back from the phone's storage with special tools. SQLite may leave remains until it uses the space again.
- No real-iPhone testing. The camera, a print measured with a ruler, the zoom viewer during a screen recording on the phone
  (see `docs/VIEWER.md`), decoding speed and importing the real pack on a device can only be checked by the user.
- The simulator runs the **synthetic fixture** (5 sets, metadata only, no card images). It is not the production catalog.
  The production catalog import path is covered only by the format tests and the Python round trip.
- Scanner: with a real iPhone camera only tried out by the owner, not counted. Accuracy was measured on photos other people took.

## Local commands

```powershell
python -m unittest discover -s pipeline -p "test_*.py" -v
python -I pipeline/build_catalog.py --root .. --fixture --out PocketArchive/Resources/Fixture/catalog.sqlite
```
