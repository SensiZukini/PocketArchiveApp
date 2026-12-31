# Accessibility

What the app does for people who use VoiceOver, large text, less motion or more contrast, how that is checked, and what is missing. The yardstick is
WCAG 2.2 AA where it fits a phone app. This is not a statement that the app conforms to it.

## What is there

- **Names.** Cards, pockets, buttons and pictures have names for VoiceOver. Decorative pictures are left out. Pockets in a binder can be opened and filled
  without dragging: by a tap, or from their menu (*Move to…*).
- **Charts in words.** The charts of a price and of what was paid say their first, last, lowest and highest value. The timeline's numbers are in the list
  below it.
- **Not by color alone.** Cards you have carry a check mark or their number, and a price that rose or fell has an arrow.
- **Text sizes.** Text follows the size set on the iPhone. Pages with cards in rows change their layout at the largest sizes.
- **Contrast.** Second-rank text is computed to keep 4.5 to 1 on every color a card can throw on the page, links 3 to 1. With
  *Increase Contrast* that text gets stronger (`Design/LightTone.swift`).
- **Motion.** With *Reduce Motion*, cards don't tilt or turn, and binder pages change without turning.
- **More than one way.** Cards can be added by the camera, from a photo, by search or from a file. The large picture zooms with two fingers, a double tap,
  or VoiceOver's up and down.

## How it is checked

| Check | Where | Does it fail by itself? |
|---|---|---|
| Contrast of text and links on every page color, light and dark | `LightToneTests` | Yes |
| Charts in words | `PriceNoteTests` | Yes |
| Apple's audit on 23 pages at two text sizes: cut words, small targets, missing names, weak contrast | `AuditTests` | No, it writes a list for a person |
| Whole tasks with very large text and in dark mode | `ArtworkFlowTests`, `ScreenshotTour` | Yes, and screenshots are looked at |

## What is missing

- **Nobody has used the whole app with VoiceOver, Voice Control or a keyboard.** That needs a person and a real iPhone.
- Apple's audit still lists texts as cut at very large sizes, mostly names on small cards and labels in rows. The full name is on the card's own page.
- Apple's audit also reports weak contrast in places. Part of that is text seen through the bar at the bottom. The rest hasn't been judged one by one.
- Printed pages have no tags for screen readers. *Checklist* prints the names instead of pictures.
- Card pictures are described by name, set and number, not by what they show, except where scenes are known.

Something doesn't work for you? [Open an issue](https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose).
