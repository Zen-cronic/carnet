# Carnet revamp: three directions

Three alternatives to the current notebook direction (grey desk, white page, red pen #D7261E, yellow highlighter #FAC609, ink-drop mascot; see `../DIRECTION.md`). Each one changes the colour scheme and the asset set and keeps the layout, the copy and the two meaning colours:

- **correction**: the colour of a struck word and its fix (today the red pen).
- **dictionary**: the marker for "the dictionary overruled the model" (today the yellow highlighter).

They map one to one onto today's `Theme` tokens (`pen` and `action` for the correction colour, `highlighter` and `onHighlighter` for the dictionary marker), so adopting one is mostly token values, one font file and a mascot swap.

The comps are HTML renders at 390 pt wide (3x), drawn from the app's real copy and layout, not Simulator captures. Fonts load from Google Fonts in the render, and running text uses the iOS system face, as in the app. Sources are in `source/` (`node render.mjs <out>` with Playwright installed).

| File | What |
|---|---|
| `direction-A.png`, `direction-B.png`, `direction-C.png` | one board per direction: tokens, app icon draft, the three screens in light and dark |
| `comps/<A,B,C>-<write,welcome,record>-<light,dark>.png` | the 18 single screens |
| `mascot-drafts.png` | the three characters in three moods at 160, 56 and 30 pt, light and dark |
| `overview.png` | today's welcome and result screens next to each direction's |

The three screens: a Write result with one correction card and a "Your words were right" card, the onboarding welcome, and the Dictionary record. The sample sentence is "Ce matin, j'ai pris la bus pour aller à la salle de sport." (la bus is fixed to le bus; the model also changed la salle to le salle, and the dictionary turned that down).

## Direction A: Grid pad

An orange grid notepad, an eraser and a blue ink stamp. The signature is the notepad orange. The dictionary's overrule is a blue ink stamp: a filled box with a thin outer ring, square to the grid (never tilted).

| Token | Light | Dark |
|---|---|---|
| desk | #ECECEC | #1A1A1A |
| page | #FFFFFF, 14 pt grid #E3E3E3 on the quoted sentence | #262626, grid #343434 |
| ink | #121212 | #F2F2F2 |
| muted | #5C5C5C | #A8A8A8 |
| correction (`pen`) | #D23F00 | #FF7A45 |
| button (`action`) / text on it | #FF5A1F / #121212, with a 2 pt ink edge | #FF5A1F / #121212 |
| dictionary (`highlighter`) / text on it | #1F4FE0 / #FFFFFF | #6E93FF / #121212 |
| disabled | #DEDEDE | #383838 |

Contrast (WCAG 2.x, computed). Light: ink on desk 15.9, ink on page 18.7, muted on page 6.7, muted on desk 5.7, correction on page 4.7, text on button 6.0, text on dictionary stamp 6.5, muted on disabled 5.0. Dark: ink on page 13.5, muted on page 6.4, correction on page 5.9, text on button 6.0, text on stamp 6.5, muted on disabled 4.9. The orange fill against the light desk is 2.6, under the 3 to 1 bar for a control's edge, so the light button carries a 2 pt ink edge (ink on desk 15.9). The correction orange and the stamp blue are close in lightness (1.4) but opposite in hue, and the stamp is a filled box with white text while the correction is coloured text, so the two never read as one.

- **Type:** Archivo at width 125 (its expanded cut), weights 800 to 850, OFL. A wide stationery-label grotesque.
- **Mascot (new):** an eraser (*une gomme*): a white rubber block, worn at one corner, in an orange paper sleeve. Eyes and brows carry the mood. It holds up the blue stamp for the dictionary moment, and eraser crumbs fall at its feet when it spots a mistake.
- **Icons:** 2.4 pt square-capped strokes.
- **Props:** the 5 mm grid on the page that quotes the sentence, the stamp, eraser crumbs.
- **App icon draft:** the happy eraser on the orange.

## Direction B: Blue ink

French school blue ink on a Seyès page, with a lime highlighter. The signature is the blue of a school fountain pen. The dictionary's overrule is a lime highlighter swipe.

| Token | Light | Dark |
|---|---|---|
| desk | #EFEFEF | #121212 |
| page | #FFFFFF, Seyès ruling #E2E2E2 on the quoted sentence | #1F1F1F, ruling #333333 |
| ink | #0D0D0D | #F4F4F4 |
| muted | #5C5C5C | #A8A8A8 |
| correction (`pen`) | #1A4BDB | #84A9FF |
| button (`action`) / text on it | #1A4BDB / #FFFFFF | #2F62F0 / #FFFFFF |
| dictionary (`highlighter`) / text on it | #CFF24A / #0D0D0D | #CFF24A / #0D0D0D |
| disabled | #DEDEDE | #383838 |

Contrast. Light: ink on desk 16.9, ink on page 19.4, muted on page 6.7, muted on desk 5.8, correction on page 6.8, white on button 6.8, button on desk 5.9, ink on lime 15.2, muted on disabled 5.0. Dark: ink on page 15.0, muted on page 6.9, correction on page 7.1, white on button 5.1, button on desk 3.7, ink on lime 15.2, muted on disabled 4.9. Every text pair passes 4.5 to 1 in both modes, so small blue text is allowed in dark mode (today's dark red is 3.1 and is limited to large bold text). The blues sit at hue 224 to 226, a true blue rather than indigo.

- **Type:** Schibsted Grotesk, weights 800 to 900, OFL. A heavy newspaper grotesque.
- **Mascot (re-treatment):** the same ink drop, now in blue ink, holding a fountain-pen nib instead of the red pen, and the lime highlighter for the dictionary moment. Same eight moods and code, new colours and one new prop.
- **Icons:** 2 pt round strokes. The selected tab is blue.
- **Props:** Seyès ruling and a blue margin on the page that quotes the sentence, the nib, the highlighter.
- **App icon draft:** the happy blue drop on lime.

## Direction C: Green pen

The green pen some French teachers now use for corrections instead of red, with a sky-blue tab for the dictionary. The signature is the green. The dictionary's overrule is a sky-blue tab, and the card it sits on gets a sky-blue left edge.

| Token | Light | Dark |
|---|---|---|
| desk | #EEEEEE | #191919 |
| page | #FFFFFF, rounded 16 pt index cards | #252525 |
| ink | #111111 | #F2F2F2 |
| muted | #5C5C5C | #A8A8A8 |
| correction (`pen`) | #087F37 | #3BD47A |
| button (`action`) / text on it | #2ECC6A / #111111, with a 2 pt ink edge | #2ECC6A / #111111 |
| dictionary (`highlighter`) / text on it | #9CCBFF / #111111 | #9CCBFF / #111111 |
| disabled | #DEDEDE | #383838 |

Contrast. Light: ink on desk 16.3, ink on page 18.9, muted on page 6.7, muted on desk 5.8, correction on page 5.1, ink on button 9.0, ink on sky tab 11.1, muted on disabled 5.0. Dark: ink on page 13.7, muted on page 6.4, correction on page 7.9, ink on button 9.0, ink on tab 11.1, muted on disabled 4.9. The green fill against the light desk is 1.8, so the light button carries a 2 pt ink edge.

- **Type:** Fredoka, weights 650 to 700, OFL. A rounded heavy face, the friendliest of the three.
- **Mascot (new):** a garden snail (*un escargot*) with a green shell. Its eye stalks carry the mood: straight up at a mistake, relaxed when idle. It carries the sky-blue tab on its shell for the dictionary moment.
- **Icons:** 2.6 pt rounded strokes with tinted fills.
- **Props:** index cards, the tab, a rounded green margin line.
- **App icon draft:** the snail on green.

## References sampled

The product-screen references are App Store listings and live sites, captured with a headless browser at 1440 and 390 wide on 2026-11-22. Colours and fonts were read from computed styles, not guessed.

| Reference (generic) | Sampled | Borrowed | Not copied |
|---|---|---|---|
| a rooster alarm-clock app's site | #EDEDED page, black, rounded heavy type, a #F6B400 accent, one mascot on every screen | the neutral desk, one character carried through every state, a black-edged pill button (A, C) | the rooster, its rounded system font |
| a wearable AI device's site | white and black, one yellow #FAC609 button, a sky-blue band #94BDFB | one loud colour used sparingly, the sky blue (C's tab) | the photography |
| an on-device memory API's site | white, dark green #163B27, chartreuse #CCDE38, heavy grotesque display, a white 3D model town | the chartreuse accent dot as the lime marker (B), heavy display type | the green, the 3D town, its fonts |
| a group-spaces social app | lime #C9FF3D, pink #E9369D, teal band, sticker collage | lime as a marker used sparingly (B) | the pink and the collage |
| a taste and planning agent app | black, pink #FF5CA8, a ring of cards | not used (no pink in this app) | everything |
| a cork homeware brand | a single object hero on a cutting-mat grid, orange #DC5000 | one object as the hero, the measured grid (A) | the photography and its type |
| a design-animation tool | grey page, a heavy green display word | a bright green as the loud colour (C) | its purple button |
| a sponsorship sales agent | near-black, chartreuse #E4F03A, measured motion | the accent budget: about five uses of the loud colour per screen | the dark field |
| a self-driving trucks site, a creative-software suite | photography, one hot pink-red, illustrations on black | nothing for these screens | everything |
| an education video companion (from a landing-page gallery) | learning modules as solid colour blocks | blocks of one colour carrying meaning | its warm tinted base |
| a furniture studio (same gallery) | object photos on flat colour fields | an object world on flat colour | the photos |
| a reading device (from a website gallery) | a calm grey page, large light serif | nothing (the serif reads as the default we avoid) | everything |
| the leading language-learning app, a maths learning app, a speaking app, a brain-training app (App Store listings) | flat characters, chunky type, one character per app | a character that acts out each state | their characters, greens and blues |

Gallery coverage: the landing-page gallery's category page loaded through a scraper (its bot check blocks a plain browser); the website gallery's entry pages loaded directly. The motion gallery's homepage loaded, but no example was watched playing, so no motion was borrowed. The app's motion stays as it is (the pupils drift and the pen taps while the model runs, one small hop at a result, nothing under Reduce Motion).

The current palette's own reference sampling is in `../DIRECTION.md`.

## Cost to adopt

All three touch the same core files and invalidate the same recordings. They differ mostly in the mascot.

**Common to all three**

- `ios/Carnet/Design/Theme.swift`: token values (about 15 lines); the display font name and file in `gabarito(...)` (rename to a neutral `displayFont`); the `NotebookPage` paper (grid or Seyès ruling instead of plain).
- `ios/Carnet/Design/Mascot.swift`: the four palette constants (ink, pen, highlighter, edge).
- `ios/Carnet/Resources/Fonts/`: the new OFL font file and licence in place of Gabarito.
- `ios/Carnet/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`: a new icon.
- 6 raw colour literals outside `Theme` (Mascot.swift, Moose.swift).
- `docs/design/DIRECTION.md`.
- Every earlier capture shows the old look. The blue-ink set is in `docs/screens/revamp/` (light, dark and the largest accessibility text size); the remaining captures under `docs/design/screens/` and `docs/screens/` are the earlier red-pen look.
- Outside this repo: the 10 gallery plates and their source (colours, two mascot SVGs), the landing page on its own branch (styles and mascot assets), the architecture diagram's colours, the video run-of-show and shot list (they name #D7261E, #FAC609 and Gabarito), and the thumbnail.

**A, Grid pad: highest cost.** A new character (an `EraserArt` beside `InkDrop.swift`, about 200 lines for eight moods). The dictionary marker changes form from a highlight swipe to a stamp box (5 uses of `Theme.highlighter` in 3 files: `ResultView.swift` for the "Your words were right" and corrected-fact cards, `LineExplainSheet.swift` and `RecordView.swift`), and the `highlighter` symbol (4 uses in the same files) needs a stamp-like replacement. Filled buttons get the ink edge. Archivo's wide cut sets about 15% longer lines, so the accessibility text sizes need a fresh check.

**B, Blue ink: lowest cost.** The ink drop keeps its shape and code. The change is its colours plus one prop (the nib replaces the red pen, about 30 lines in `InkDrop.swift`). The highlighter stays a highlighter, only lime. Story beats that mention "the mascot holds up the highlighter" still hold.

**C, Green pen: middle cost.** A new character (a snail, about 200 lines). The marker becomes a tab plus a card edge (the same 3 files). Filled buttons get the ink edge.

**Keep the current design:** no cost.

## Risks

- **A:** orange and cobalt are a common sports-brand pairing. Here it stays as one stamp on a mostly grey page. The wide display face is less legible at small sizes.
- **B:** a single blue accent on neutral is close to a stock app theme. The heavy newspaper face, the Seyès page and the lime marker are what separate it. It changes the least, so it looks the most like today's app with a colour swap.
- **C:** green usually means "right", and here it marks what was wrong. In France green correcting pens are a known practice, but a viewer abroad may not know that. Rounded type and a snail read younger than the other two.
