# Contributing

Thank you for looking at this. Bug reports, ideas, pictures of a page that looks wrong on your phone, documentation and code are all welcome.

## Before you start

- **A bug or an idea?** [Open an issue](https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose). A screenshot helps more than a long description.
- **A small fix?** Just send a pull request.
- **Something bigger?** Please open an issue first, so we can agree on it before you spend an evening on it.

## Run it

You need a Mac with Xcode 16.4 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and Python 3 with Pillow for the demo cards.

```sh
git clone https://github.com/SensiZukini/PocketArchiveApp.git
cd PocketArchiveApp
xcodegen generate                                   # makes PocketArchive.xcodeproj from project.yml
python3 scripts/make_demo_pack.py --out /tmp/demo   # draws about 1,500 made-up cards, a few seconds
open PocketArchive.xcodeproj
```

In Xcode, choose **Product → Scheme → Edit Scheme → Run → Arguments** and add these, then run it on an iPhone simulator:

```
-demoCatalog /tmp/demo
-demoCollection
```

You get a whole app with drawn cards and a made-up collection that is gone when you quit. Add `-demoScan` to try the scanner's screens on
drawn cards, and `-keepData` to keep what you change. These switches exist only in debug builds.

### Without a Mac

Open a pull request; a draft is fine. GitHub Actions builds the app, runs every test on a simulated iPhone and attaches the screenshots
to the run, so you can see your change. (For your first pull request, the maintainer has to start it.) The Python parts (`pipeline/`, `scripts/`) run anywhere.

## Test it

```sh
python3 scripts/check_repo.py                             # nothing private or oversized is tracked
python3 scripts/rights.py                                 # everything has a listed origin, and only listed servers are asked
python3 -m unittest discover -s pipeline -p "test_*.py"   # the data build
```

The app's own tests run in Xcode with **Product → Test**. [TESTING.md](TESTING.md) says which test covers what, and what no test covers.
Run `sh scripts/install_hooks.sh` once and the first check runs before every push.

If you fix a bug, please add a test that fails without the fix. If you change a page, look at it in light and dark mode and with large text.

## A few rules

- **No card pictures, logos, card text, model weights or packs** in the repository, not even as test data. They
  belong to others. Demo pictures are drawn by `scripts/make_demo_pack.py`.
- **No way to take a card picture out of the app.** No saving, sharing, copying or printing of pictures. What leaves is a backup of one's own data
  and inserts with words on them. `scripts/rights.py` finds the system's usual ways. Pages that show artwork large also say which card it is.
- **Nothing made up.** The app doesn't show a similar picture in place of a missing one, or a price without its source.
- **Nobody's collection gets lost.** Saved data only gains fields, each with a default, and older backups must still open.
- **Nothing leaves the phone without a yes.** The app asks two servers, for prices and for card pictures the pack doesn't have, and only once
  somebody has allowed it. That tells the server which sets and cards it is about, so say so where the app explains it. Every request goes through
  `App/Online.swift`. A new server, package or kind of data needs an entry in `compliance/rights.json` and `docs/DATA_INVENTORY.md`. A test never asks the
  real server for a picture.
- **Everything has an origin.** A file that isn't source text, a licence and a server have to be listed in `compliance/rights.json`, with
  where the licence is written. `python3 scripts/rights.py` finds what isn't. Nobody approves a source but the project's owner.
- Words in the app are short and plain.

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the parts fit together.

## How builds work

`project.yml` generates the Xcode project; the project itself isn't in the repository. **Build unsigned IPA** and **Simulator screenshots** run on
pull requests to `main`. On pushes to `main` the first one runs both.

- Only `main` publishes builds (`pocket-archive-build-N`), and only after every part of the simulator tests has passed for exactly the files of
  that commit (`scripts/tested.py`). A part that passed in the pull request counts, and isn't run again, when the merge changed no file: so merge
  a tested pull request that is up to date with `main`. A part that failed, was cancelled or got no Mac holds the build back; **Re-run failed
  jobs** brings it through, and the build is published by itself. The scanner's own check isn't waited for: there is often no Mac for it.
- Builds and previews are published only when the owner has said yes to every server the app asks, once for releases and once for previews
  (`"decisions"` under `online` in `compliance/rights.json`). What has no yes is left out of the build by its switch, `ENABLE_PRICES` or
  `ENABLE_CARD_IMAGES` (`scripts/rights.py --switches release`), and `--publish` checks the finished app again. So a decision changed there changes the
  next build; builds that are out stay as they are. For now, previews have pictures and prices, and builds of `main` have pictures only. The
  notes of a build say what it can ask for.
- A pull request with the `preview` label publishes `pocket-archive-preview-N` from its current commit, without waiting for its tests. Its notes say which tests
  had passed by then. The newest three builds and five previews stay; screenshots are in `main-screens` and `pr-<number>-screens`, replaced by every run.
- A full test run takes eight Macs, so a push should be worth one. Put related fixes into **one pull request** and push them together:

  | Commit message says | What runs |
  |---|---|
  | nothing special | Everything, and a preview with the `preview` label. For a finished batch, and always for the last commit before merging. |
  | `[no preview]` | Unfinished work: the unit tests, the UI tests on the fixture and the pack installs, and the parts that walk through the pages you changed. Nothing when the app and its tests are unchanged. |
  | `[no preview] [test: lists walk]` | Only the named parts (`checks`, `lists`, `binders`, `artwork`, `photos`, `walk`). |
  | `[skip ci]` | Nothing. For documentation only. |

- After a failure that has nothing to do with the change, run only the failed jobs again; the app isn't built again for that.
- The slow `scanner` job, with the real models inside the app, runs on a pull request only with the `scanner` label, and there
  on an Intel Mac alone. `main` adds an arm64 one. On macOS 26 it runs only by hand: Apple's Core ML crashes there.
- Xcode and XcodeGen versions are pinned in `.github/actions/setup-toolchain/action.yml`. Dependabot proposes updates of actions every month.
- The build number is the run's number: **Profile → Settings → Data status → App version**.

By contributing you agree that your work is published under the project's [MIT license](LICENSE).
