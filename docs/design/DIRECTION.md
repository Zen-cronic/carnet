# Carnet design direction

Carnet looks like a French school notebook. Your writing sits on a white page, the teacher's corrections are in red pen, and a yellow highlighter marks the one place the dictionary overruled the model. A small sparrow holding the red pen reacts to each check.

## The signature detail

**The red pen.** Wherever Carnet corrects you, it works like a teacher marking a page. Your wrong words are struck through in red and the fix is written in red right next to them. The page that quotes your sentence has a red margin line set in from the left edge, the main button is the same red, ticks for checked facts are red, the selected tab is red, and the mascot holds the same red pen. This detail appears on every screen. Future screens (the weekly plan, reading and listening) reuse the page, the margin line and the red-pen strike.

## Mascot

A chubby house sparrow, the bird the French call a *piaf*. It has a grey crown, pale cheeks, two big round eyes, a black bib, an orange beak and a short tail, and it holds a red ballpoint pen. It is drawn in code from circles and ellipses (`ios/Carnet/Design/Piaf.swift`), so it stays sharp at any size and needs no image files. It has five moods, and each one follows the check:

| Mood | When | What it does |
|---|---|---|
| writing | nothing written yet | full size under the Check button, eyes down, pen over a blank notebook page |
| idle | text typed, waiting for Check | small in the header, looking at you |
| thinking | the model is running | eyes look up and drift, pen taps (still when Reduce Motion is on) |
| spotted | fixes found | in the header: brows up, a red "!" by its head, pen raised, one small hop (no hop under Reduce Motion) |
| happy | nothing flagged | full size under the sentence, eyes closed in a smile. No tick: nothing flagged is not a promise that nothing is wrong |
| asleep | Apple's on-device model is unavailable | inside the panel that gives the reason, under the "Check in the cloud" button, eyes closed, no pen, two "z" |

The Listen tab uses the same sparrow: small in its header, full size when there is no pack yet, and next to a scene's score (pleased at a full score, pen raised at a miss).

The mascot's name is used only in code and docs. The interface never names it, so there is no made-up word on screen.

## Palette

Neutral base and one loud signature colour (the red pen), plus a yellow highlighter used for a single job.

| Token | Light | Dark | Role |
|---|---|---|---|
| desk | #EDEDED | #1E1E1E | screen background |
| page | #FFFFFF | #2A2A2A | cards (notebook pages) |
| ink | #111111 | #F2F2F2 | text, including the learner's own words |
| muted | #5E5E5E | #A6A6A6 | secondary text |
| pen (signature) | #D7261E | #FF6157 | strike lines, corrections, page margin, ticks, selected tab |
| action | #D7261E | #D9302A | primary button fill (a saturated red in both modes) |
| onAction | #FFFFFF | #FFFFFF | text on the red button |
| highlighter | #FAC609 | #FAC609 | only "Corrected by dictionary" |
| ruling | #DCDAF2 | #2F2D44 | reserved for page ruling (off: lines that don't follow the text look messy) |

Mascot illustration colours: feather #8A5A3B, wing and tail #6E4128, belly #F3DFB8, crown #8E8E8E, cheek #F7F1E6, beak #F29A1F, outline #111111, pen #D7261E. In dark mode the bird gets a #F2F2F2 edge so its outline and legs stay visible.

Contrast (WCAG 2.x, computed): ink on desk 16.1, ink on page 18.9, muted on page 6.5, muted on desk 5.5, pen on page 5.0 (red text appears only on pages), white on the red button 5.0, ink on highlighter 11.8. Dark: ink on page 12.8, muted on page 5.9, muted on desk 6.9, pen on page 4.9, white on the red button 4.8, the red button against the desk 3.5.

**Why this palette.** It is a neutral grey desk and white pages, one loud colour, and a highlighter yellow that appears only when the dictionary overrules the model. There are no gradients, no purple, indigo or teal, and no tinted "tasteful" neutrals. It is not cream paper with a serif and a rust accent either: the page is pure white on a cool grey desk, the type is a heavy grotesque, and the red is a real red ballpoint. Every colour comes from an object a French learner has handled: a Seyès notebook, a ballpoint pen and a highlighter.

## Type

- **Display, and the learner's quoted sentence:** Gabarito, weights 560 to 900. SIL Open Font License, bundled at `ios/Carnet/Resources/Fonts/` with its licence. It is a chunky geometric grotesque with some character. It was picked so the app does not borrow another product's typeface.
- **Running English text (explanations, labels):** the iOS system text face. Recorded exception: Dynamic Type, French accents and native legibility matter more here than a second custom face.

## Layout rules

- The learner's sentence comes back on one page, marked up. That page alone carries the red margin.
- Each change gets a plain card that leads with the grammar fact, then the model's explanation, then where the change came from.
- Content always clears the floating tab bar.
- Ticks for checked facts and right answers are ink. Red marks only what was wrong.
- Only buttons have outlines or fills. Status lines ("Ready offline", "Checked by dictionary") are plain labels with an icon. The highlighter fill is used only for a fact the dictionary corrected.
- A failed check explains itself above the Check button, and that button is the retry.

## Motion

- The mascot's pupils drift and its pen taps while the model runs. This stops under Reduce Motion.
- The result fades in over 0.2 s (ease-out).
- There is no zoom, parallax or staggered fade.

## Patterns studied

Before drawing anything we looked at shipped iOS apps for language practice, writing feedback and mascots. Patterns kept:

- The learner's original sentence shown next to the corrected one, rather than a corrected sentence alone.
- One card per correction, each with a short rule.
- "What you wrote" against "the right answer", which became the strike-and-replace mark.
- A mascot peeking in at the moment of a mistake, which became the spotted mood.
- A mascot acting out an empty or offline state, which became the asleep mood for "model unavailable".
- One character carried through every state of an app, never a different illustration per screen.
- A neutral base, one saturated colour, heavy display type and pill buttons.

Patterns left out: sparkle icons for AI, dark glass panels, green "correct" colours, verified-seal badges, gamified streak chrome, and tilted badges.

## Concept images (generated, 8 images)

Saved in `docs/design/concepts/`. These are concept images only. None of them ships in the app.

| File | Prompt (short) | Verdict |
|---|---|---|
| mascot-a-sparrow-colours.jpg | Paris sparrow with a red pen, three body colours, proud and puzzled | chosen species. Brown reads warmest and keeps red for the pen |
| mascot-a-sparrow-expressions.jpg | sparrow, four expressions, props: red pen and a Seyès notebook | mood set |
| mascot-b-notebook.jpg | a notebook (cahier) as a character with a red pen | cute but boxy, and it competes with the page cards |
| mascot-c-red-pen.jpg | a red pen as a character | reads as an office-assistant character, and the long thin body leaves little face to read |
| palette-notebook-objects.jpg | Seyès page, red-pen correction, Bic pen, sparrow, swatches, "Vérifié." | palette source |
| screen-concept-light.jpg | light check screen mock | layout check. Its teal chips were rejected |
| mascot-chosen-states.jpg | simplified geometric sparrow in five states | drawing reference for `Piaf.swift` |
| screen-concept-dark.jpg | dark check screen mock | dark-mode check. Its tilted yellow chip was rejected (no tilted badges) |

The final mascot is our own vector drawing in SwiftUI, not a generated image.

## Screens

Real Simulator captures (iPhone 17 Pro, iOS 26.5 Simulator), with Apple's on-device model running through the host. Every check result is a real check of the sentence shown, with no tool calls (the default). The unavailable and failed states are shown with debug-only launch flags. The Listen captures use the bundled pack.

| File | State |
|---|---|
| screens/check-empty-light.png, screens/check-empty-dark.png | nothing written yet |
| screens/check-loading-light.png | the model is running |
| screens/check-result-light.png, screens/check-result-dark.png | one gender fix, explained by the dictionary |
| screens/check-auxiliary-light.png, screens/check-auxiliary-cards-light.png | an auxiliary fix and a gender fix, then their cards |
| screens/check-two-changes-light.png | two gender fixes, with the corrected sentence |
| screens/check-nothing-flagged-light.png, screens/check-nothing-flagged-dark.png | nothing flagged |
| screens/check-unavailable-light.png, screens/check-unavailable-dark.png | Apple's on-device model can't run |
| screens/check-failed-light.png | the check didn't finish |
| screens/listen-packs-light.png, screens/listen-packs-dark.png | the Listen tab with this week's pack |
| screens/listen-pack-light.png | one pack's scenes |
| screens/listen-scene-graded-light.png, screens/listen-scene-graded-dark.png | a scene with answers marked |
| screens/listen-explain-light.png, screens/listen-explain-dark.png | a line explained on the phone, with its grammar facts checked |
