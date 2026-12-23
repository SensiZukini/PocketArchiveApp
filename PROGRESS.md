# Progress (resume here)

## 2026-12-17 checkpoint 1

Done:
- Local audit, missing-image fill (HF range reads + 38 single fetches), identity cross-check, production catalog
  and 3.03 GB pack built at `<Pocket Archiveq>/PocketArchiveWork/` (outside git).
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
