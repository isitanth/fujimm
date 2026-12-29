# fujimm identity: the corrected icon and the refined word

25 December 2026. One icon, one word, two lockups. The directions are the ones already chosen: the
"carte" icon and the "rhythm" wordmark. Before and after, side by side: `identity-sheet.png`.

| Path | What |
|---|---|
| `App/Resources/AppIcon.icon` | The icon, an Icon Composer document; `scripts/bundle-app.sh` compiles it |
| `logotype/` | The word in black and in white; horizontal and stacked lockups, `-dark` with a white word |
| `source/` | `build_icon.py` and `build_wordmark.py` write the two above (Python standard library only) |
| `identity-sheet.png` | Before and after, at every size that matters |

The exploration that led here is in `design/icon`, which is not in the published
repository.

## The icon

Sizes in canvas points (1024). macOS draws a 26 px body in a 32 px icon and a 14 px one at 16 px.

| | Before | After | At 32 px | At 16 px |
|---|---|---|---|---|
| Gap, left of and above the slider | 14 | 40 | 0.36 to 1.02 px | 0.55 px |
| Slider | 106 x 57 | 180 x 72 | 4.6 x 1.8 px | 2.5 x 1.0 px |
| Free rail, right of the slider | 166 | 100 | 2.5 px | 1.4 px |
| Rail, length x depth | 286 x 71 | 320 x 112 | 8.1 x 2.8 px | 4.4 x 1.5 px |
| Right tooth | 82 | 120 | 3.0 px | 1.6 px |
| Chamfer | 88 | 140 | 2.2 to 3.6 px | 1.9 px |
| Card, 4:3 | 680 x 510 | 720 x 540 | 18.3 x 13.7 px | 9.8 x 7.4 px |

- **Slider and rail stay two things.** Merging them into one cut-out was rendered too: clean at 32 px, but the
  switch is gone, and with it "the card is only ever read". At 16 px it is also paler, petrol instead of ink.
- **Pixel grid.** The card grew by 6 % so that its sides, the rail's walls and roof and the slider's facing
  edges fall within 0.15 px of a pixel edge at 32 px. In Apple's own 32 px render of the old icon, the row
  above the slider was a third gap and came out white, so a gap has to own its whole pixel.
- **Rail.** The slider is parked at LOCK, 40 on its left, 100 on its right; the rail is 2.9 times as long as deep.
- **Fills, the only two values changed in `icon.json`.** Tinted slider: gray 0.35 to white, like the card. The
  same entry serves the clear icons. Default slider: a darker ink, 0.110,0.160,0.190 to 0.045,0.080,0.100,
  which lifts its contrast with the petrol around it from 2.4:1 to 3.0:1. The review did not ask for that one.
- **Kept:** landscape 4:3, two shapes, no overlap, petrol, radii by role (40 outside, 20 everywhere else).

## The word

- **Pitch.** 70 between stems inside a letter, as before; 60 between letters, was 70. Tried from 54 to 66: at
  60 the crossbar of f stops 17 from the u, one stroke, which is still 1 px at an x-height of 6 px; below that
  the two close up, above 64 the word still looks spaced out beside the icon. Ink 6.93 X wide, was 7.43.
- **Joins.** Where the bowl of u and the arches of m leave a stem, the stroke thins from 16 to 12: outer arc
  43 to 34, inner arc 27 to 32, on that side only. The dark spot at the middle of m drops from 34 % to 24 %
  above a plain stem, the one in u from 31 % to 23 % (ink blurred by about one stroke).
- **Kept:** stroke 16, crossbar 14, radius 35, ascender 150, descender -50, overshoot 1.5, dots 19.
- **Lockups** follow LOGOTYPE.md: symbol 2.5 X, centered on the x-height band, 0.75 X before the word; or 4 X,
  1.5 X above the x-height line. Clear space of 1 X is inside the viewBox. Its minimum sizes still hold.

## What was checked, and how

- The written files, rasterized at 4096 px: one card, one slider, 0 px of overlap, nearest distance 40.
- Lightness (L*) in the 32 px preview: card 98, gap 31 to 37, slider 7. In Apple's render of the old icon the
  left gap was one blurred pixel at 48 and the row above was as white as the card. At 16 px rail and slider
  read 10 to 45; in Apple's render of the old icon, 34 to 92.
- The preview against Apple's renders of the old icon at six sizes: mean difference 4 to 8 out of 255.
- Small sizes drawn from the vectors at that size, and also scaled down from 1024 px: both keep the gap at 32 px.
- The original word, rebuilt, against `overview.png`: 7.43 X, 0.2 % rms. Only then was it changed.
- Every SVG in librsvg 2.58 and Chrome 159: same picture, only edge pixels differ (mean under 1 out of 255).

## What needs the Mac

Icon Composer was not available, so no Apple render of the new icon exists yet. From the repository root:

```bash
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
ICON=App/Resources/AppIcon.icon
for r in Default Dark TintedLight TintedDark ClearLight ClearDark; do for w in 512 26 14; do
  "$ICTOOL" $ICON --export-image --output-file /tmp/$r-$w.png --platform macOS --rendition $r \
    --width $w --height $w --scale 1 --design-generation 27
done; done
```

26 and 14 px are the bodies of the 32 and 16 px icons. Look at the slider in TintedDark and in the clear icons,
now white, and at the dark line above it at 26 px. CoreSVG was not tried on the lockups either.

## Still weak, and left to do

- At 16 px the gap is half a pixel: slider and rail read as one dark mark, not as a switch.
- The floppy echo is not gone: a 40 point gap needs a deeper rail (21 % of the height, was 14 %). The landscape
  format and the larger cut corner hold it off.
- In the tinted and clear icons card and slider are the same white; only the gap tells them apart.
- `design/icon/carte` keeps the icon of 12 December: its `source/make.py` builds that one, `glyphs.py` borrows its
  drawing code, and its notes and `LOGOTYPE.md` give the figures from before.
