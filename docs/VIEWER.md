# The close-up card viewer

Why the viewer of builds up to 47 could lose the card and, on the owner's iPhone, end in the lock screen; what replaced it; and
what is proven and what is not.

## What was reported

Zoomed all the way in, the card sometimes glitched or vanished while the background and the buttons stayed. Doing the same while
the screen was being recorded ended, every time, with a spinner and the lock screen. That is what iOS looks like when the
process that draws the screen for every app is started again.

## What the owner's recording shows

A recording of build 47 on their iPhone (24 December 2026, 1206 × 2622, up to 60 pictures a second) lasts 4.2 seconds. The zoom was
measured in every frame by matching it with the card at rest:

| Zoom | Time until the next frame |
|---|---|
| 1 to 1.96 times | about 17 ms, for 3.8 seconds (never over 30) |
| 2.1 | 50 ms |
| 2.3 | 67 ms |
| 2.7 | 68 ms |
| 3.0 | 132 ms |
| 3.6 | 100 ms |
| 4.2 | none, the recording ends |

From the first movement of the zoom to the end it took 0.6 seconds. Two screenshots of the same viewer show the other half of the report:
the card as close as it goes, and the same screen without the card, with the backdrop, the button and the hint still there.

So it isn't the recording that is slow, nor the page: everything is on time until the card is about twice its size, and then each frame
costs more than the one before. That fits what is described below, where the cost of a frame grows with the zoom.

## What the old viewer did

It put four things on the card (foil, rounded corners, a group for the tilt, a soft shadow) and scaled all of that up to six
times with `scaleEffect`. A mask, a blend, a group or a shadow can't be drawn straight to the screen. The system first
draws it into a picture of its own, **at the size it is shown**. At six times the size of a card on a 393 pt wide iPhone one such
picture is 6,138 × 8,574 pixels, 201 MB; on a Pro Max 260 MB. The old viewer needed several of them for every frame, and the
moving foil and the shadow asked for new frames all the time.

That memory isn't the app's. It belongs to the process that draws the screen for every app, which iOS gives a fixed limit.

## Measured

The same gestures with the old and the new viewer, on the same simulator and Mac (GitHub's `macos-15-intel`, iPhone 16 Pro,
commit `4132377`), as the most memory each process held in MB. In the simulator the graphics memory sits in `SimMetalHost`.

| Phase | New | Old |
|---|---|---|
| At rest | 174 | 412 |
| Two taps closer (2.6 and 2.4 times) | 173 | 1,414 |
| As close as it goes (6 times) | 205 | 1,921 |
| Moved around there | 174 | 1,934 |
| As close as it goes, screen recorded | 174 | 1,920 |
| Moved around, screen recorded | 174 | 1,934 |
| Closed again | 185 | 173 |

The app itself held about 60 MB with both, and the other processes showed no difference worth naming. The card stayed visible
with both and nothing crashed: a Mac has the memory an iPhone hasn't. Recording made no difference here, so why it made the restart
certain on the phone isn't explained by these figures.

**So this is a very likely cause, not a proven one.** The restart could not be reproduced without a phone. Certain is only that the
old viewer asked the screen's process for about ten times as much memory at exactly the step that failed, that the frames on the phone
got slower at exactly that step, and that the new one doesn't ask for it.
On the phone, Settings → Privacy & Security → Analytics & Improvements → Analytics Data keeps a record of such restarts: an
entry `JetsamEvent-…` from that minute would name the process that ran out of memory.

To repeat the measurement: `tools/viewer-check/watch.py`, `ViewerTests.testMeasure` and the old viewer's code are in commit `4132377`.

## What the new one does

- One finished bitmap in a `UIScrollView`, the way Photos does it, and nothing else while zoomed. The system only has to draw the
  part of it that is on screen, so the cost is the same at every zoom.
- The tilt belongs to the card at rest, and the backdrop is a plain gradient instead of a blur. The foil effect is gone since
  2026-12-31: clipped to the card's shape, it no longer blended with the picture but lay over it as a pale film, up to 35 of 255
  steps, until one came closer.
- Corners are part of the bitmap, so nothing has to be masked.
- Six times is still the closest. Above 1.5 times an enlarged copy with twice the pixels takes over, so edges stay clean.
- `ImageLoader` decodes the picture once at the size it is needed. The comparison of two printings uses the same view.

## Tests

`PocketArchiveUITests/ViewerTests.swift` runs in the simulator: all the way in and out, moving in every direction, ten quick
rounds of zooming, eight rounds of closing and opening while zoomed, four different cards, and the same colors on the card's page,
at rest and close up. At every stop it looks at a screenshot and fails when
the card isn't in it. A simulator can't show what a phone's memory limit does, so the phone has to be tried by hand.
