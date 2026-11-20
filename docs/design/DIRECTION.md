# Carnet design direction

Carnet looks like a French school notebook. Your writing sits on a white page, the teacher's corrections are in red pen, and a yellow highlighter marks the one place the dictionary overruled the model. A small drop of black ink holding the red pen reacts to each check.

## The signature detail

**The red pen.** Wherever Carnet corrects you, it works like a teacher marking a page. Your wrong words are struck through in red and the fix is written in red right next to them. The page that quotes your sentence has a red margin line set in from the left edge, the main button is the same red, ticks for checked facts are red, the selected tab is red, and the mascot holds the same red pen. This detail appears on every screen. Future screens (the weekly plan, reading and listening) reuse the page, the margin line and the red-pen strike.

## Mascot

A drop of black ink, the kind a fountain pen leaves on a school page (*une goutte d'encre*). It has a teardrop body with a pointed tip that can curl, two white oval eyes, short arms and two small feet, and it holds the teacher's red ballpoint pen. It is made of the notebook's own materials: black ink, a white page, the red pen and, for one job, the yellow highlighter. It adds no new colour, and it can't be mistaken for a bird or an owl. It is drawn in code from curves (`ios/Carnet/Design/InkDrop.swift`, shown through the `Mascot` view in `Mascot.swift`), so it stays sharp at any size and needs no image files.

The tip always keeps its curl, so the outline stays the same character. Each state changes the pose, not just the eyes, so it still reads at 32 pt. On the Write tab the header keeps a fixed slot for it at 84 pt, even when the drop is drawn below, so the text beside it never reflows:

| Mood | When | What it does |
|---|---|---|
| writing | nothing written yet | full size under the Check button, leaning toward a blank notebook page, eyes down, pen ready |
| idle | text typed, waiting for Check | small in the header, looking at you, tip in a small curl |
| thinking | the model is running | the tip curls into a question-mark hook, a trail of three dots rises beside its head, eyes look up and drift, the pen taps (all still when Reduce Motion is on) |
| spotted | fixes found | in the header: the tip stands taller with only a small flick, eyes wide with raised brows, pen raised, a red "!" by its head, one small hop |
| highlighting | the dictionary corrected a fact the model got wrong ("Corrected by dictionary") | in the header: the tip tall, holding up the yellow highlighter, eyes on it, one small hop |
| happy | nothing flagged | full size under the sentence, eyes closed in a smile. No tick: nothing flagged is not a promise that nothing is wrong |
| asleep | Apple's on-device model is unavailable | inside the panel that gives the reason: the same drop slumped lower and wider, its curl drooping, eyes closed, feet out front, no pen, two "z" drawn by the curl |
| failed | the check didn't finish | in the header: the drop leans over, eyes are two x marks, ink has spilled at its feet and the pen lies dropped in front |

The hop is skipped under Reduce Motion. In dark mode the drop stays black and one light #F2F2F2 edge runs around the whole figure, pen and highlighter included The thinking dots and the "z" turn light so they don't vanish. Below about 44 pt the pen, highlighter and "!" are drawn larger, the eyes grow, and the writing state gets a small page under the pen, so each state keeps one clear cue at about 25 pt.

The Listen tab uses the same drop: small in its header, full size when there is no pack yet, and next to a scene's score (pleased at a full score, tip up and pen raised at a miss).

The mascot's name is used only in code and docs. The interface never names it, so there is no made-up word on screen.

### Shortlist: the ink drop and a young moose

The ink drop is the default. A young Québec moose (*orignal*) is on the shortlist with the same eight moods behind the same `Mascot` view (`ios/Carnet/Design/Moose.swift`). It is pale stone-grey with a heavy outline, flat paddle antlers with three rounded points, a long drooping nose, and the red pen as the only accent. It holds the yellow highlighter for "Corrected by dictionary". Its antlers droop when it is asleep or after a failed check, and its ears go up at a mistake. Debug builds switch between them with the launch flag `-mascot moose` or `-mascot inkdrop`. There is no setting in the app.

### Why an ink drop

The first mascot, a sparrow drawn from circles, was read as an owl by a fresh reviewer (big round eyes on an egg-shaped body). Three new directions were drawn as concept boards (see the table below): a notebook with a face on its cover label, a young moose, and an ink drop. The ink drop was picked because:

- it belongs to the notebook world the app already uses, and its colours are the palette's own (ink, page, pen, highlighter).
- its silhouette carries the state (a curl, a straight tip, a slump, a spill), the way strong app mascots put personality in pose and eyes and stay the same character on every screen.
- it holds the trust moment: it raises the yellow highlighter exactly when the dictionary overrules the model, and the red pen when it finds a mistake.
- it is a few curves, so it draws cleanly in code at every size.

The runners-up: the notebook read as a small robot with a screen for a face, and a black notebook with an elastic strap looks like one well-known brand. The moose reads instantly and is a nice Québec link, but it is detailed (wide antlers, a long muzzle), less legible at 32 pt, and it doesn't come from the notebook world.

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

Mascot illustration colours: ink #111111, eyes white, pen #D7261E, highlighter #FAC609 (only in the highlighting state). In dark mode the drop gets a #F2F2F2 edge so its outline and feet stay visible. The shortlisted moose adds fur #D6D0C6 and nose #8F887E, with the same ink outline, pen and highlighter.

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

## Concept images (generated)

Saved in `docs/design/concepts/`. These are concept images only. None of them ships in the app.

| File | Prompt (short) | Verdict |
|---|---|---|
| mascot-a-sparrow-colours.jpg | Paris sparrow with a red pen, three body colours, proud and puzzled | chosen species. Brown reads warmest and keeps red for the pen |
| mascot-a-sparrow-expressions.jpg | sparrow, four expressions, props: red pen and a Seyès notebook | mood set |
| mascot-b-notebook.jpg | a notebook (cahier) as a character with a red pen | cute but boxy, and it competes with the page cards |
| mascot-c-red-pen.jpg | a red pen as a character | reads as an office-assistant character, and the long thin body leaves little face to read |
| palette-notebook-objects.jpg | Seyès page, red-pen correction, Bic pen, sparrow, swatches, "Vérifié." | palette source |
| screen-concept-light.jpg | light check screen mock | layout check. Its teal chips were rejected |
| mascot-chosen-states.jpg | simplified geometric sparrow in five states | drawing reference for the first mascot (replaced) |
| screen-concept-dark.jpg | dark check screen mock | dark-mode check. Its tilted yellow chip was rejected (no tilted badges) |

The second mascot round (13 images, fal `nano-banana-2` for the 12 direction boards and `nano-banana-pro/edit` for the lineup). Every prompt asked for a flat 2D vector character, a thick even black outline, flat fills with no gradients or shading, a plain #EDEDED background, one red (#D7261E) only on the pen, and personality from the eyes and pose.

| File | Prompt (short) | Verdict |
|---|---|---|
| mascot2-a1-notebook-moods.jpg | a black school exercise book, its white cover label as the face, holding a red pen, four moods | reads as a small robot with a screen for a face |
| mascot2-a2-notebook-opens.jpg | the notebook opening like a mouth to show ruled pages | the open pages are charming, but too detailed for 32 pt |
| mascot2-a3-notebook-highlighter.jpg | spiral notebook highlighting a line with the yellow highlighter | strongest notebook board |
| mascot2-a4-notebook-states.jpg | notebook asleep, failed, writing, holding the highlighter | the elastic strap version looks like one well-known notebook brand |
| mascot2-b1-moose-moods.jpg | young Québec moose with paddle antlers, red pen, four moods | reads instantly as a moose, charming |
| mascot2-b2-moose-heads.jpg | four moose head simplifications for small sizes | the antlers make it wide and busy at small size |
| mascot2-b3-moose-highlighter.jpg | moose highlighting a line, pen hooked on an antler | runner-up. Good attitude, but not from the notebook world |
| mascot2-b4-moose-states.jpg | moose asleep, failed, writing, spotted | |
| mascot2-c1-inkdrop-moods.jpg | a drop of black fountain-pen ink with a curled tip, red pen, four moods | chosen. One silhouette, the palette's own colours |
| mascot2-c2-inkdrop-strike.jpg | the drop striking a word in red, then stretching into an underline | the drop is part of the marking, not decoration |
| mascot2-c3-inkdrop-highlighter.jpg | the drop holding the yellow highlighter | source of the highlighting state |
| mascot2-c4-inkdrop-states.jpg | drop asleep as a puddle, failed as a splat, writing, spotted | the outline carries the state |
| mascot2-c5-inkdrop-lineup.jpg | the chosen drop in all eight states | drawing reference for `InkDrop.swift`. Its asleep puddle looked like a hat brim, so the drawn version slumps instead |

The final mascot is our own vector drawing in SwiftUI, not a generated image.

## Screens

Real Simulator captures (iPhone 17 Pro, iOS 26.5 Simulator), with Apple's on-device model running through the host. Every check result is a real check of the sentence shown, with no tool calls (the default). The unavailable, failed and dictionary-correction states are shown with debug-only launch flags. The status bar is overridden to 9:41 with a full, not charging, battery. The Listen captures use the bundled pack.

| File | State |
|---|---|
| screens/mascot-moods-light.png, screens/mascot-moods-dark.png | every mascot state at 84, 46 and 28 pt (debug-only `-mascotSheet`) |
| screens/check-empty-light.png, screens/check-empty-dark.png | nothing written yet |
| screens/check-idle-light.png | text typed, before Check |
| screens/check-loading-light.png | the model is running |
| screens/check-result-light.png, screens/check-result-dark.png | one gender fix |
| screens/check-corrected-light.png, screens/check-corrected-dark.png | the dictionary corrected the model's gender fact (debug-only `-simulateDictionaryCorrection`: a fixed model answer through the real dictionary check) |
| screens/check-auxiliary-cards-light.png | an auxiliary fix and a gender fix, their cards |
| screens/check-nothing-flagged-light.png, screens/check-nothing-flagged-dark.png | nothing flagged |
| screens/check-unavailable-light.png, screens/check-unavailable-dark.png | Apple's on-device model can't run |
| screens/check-failed-light.png, screens/check-failed-dark.png | the check didn't finish |
| screens/listen-packs-light.png, screens/listen-packs-dark.png | the Listen tab with this week's pack |
| screens/listen-pack-light.png | one pack's scenes |
| screens/listen-scene-graded-light.png, screens/listen-scene-graded-dark.png | a scene with every answer right |
| screens/listen-scene-miss-light.png, screens/listen-scene-miss-dark.png | a scene with one answer wrong |
| screens/listen-explain-light.png, screens/listen-explain-dark.png | a line explained on the phone, with its grammar facts checked |

The same set for the shortlisted moose (`-mascot moose`) is in `screens/moose/`, with the same file names: check-empty, check-loading, check-result, check-corrected, check-nothing-flagged, check-unavailable, check-failed, listen-packs, listen-scene-miss and mascot-moods, in light and dark (check-loading in light only).
