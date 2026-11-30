# Carnet design direction

Carnet looks like a French school notebook written in blue ink. Your writing sits on a white ruled page, each correction is struck and rewritten in blue ink, and a lime highlighter marks the one place the dictionary overruled the model. A small drop of blue ink holding a fountain pen reacts to each check.

This is the blue-ink direction, picked on 2026-11-22 from three alternative directions. It replaced the red-pen direction (grey desk, red #D7261E, yellow highlighter #FAC609, Gabarito); the captures under `screens/` and `../screens/` other than `../screens/revamp/` show that earlier look.

## The signature detail

**Blue ink.** French pupils write in blue ink, and Carnet marks your sentence the same way. Your wrong words are struck through in blue and the fix is written in blue right next to them. The page that quotes your sentence has a neutral margin line set in from the left edge and one faint rule under each line of your sentence, spaced from the font's own line height so the words sit on the lines at every text size. The Listen scene and each Listen question keep the margin. Since 2026-11-30 the app uses both brand colours, as the Chrome extension does: blue for corrections and for what to do next (the header band, the main button, the "things to fix" banner, chips and the selected tab), lime for the dictionary (its ticks sit on a lime disc, and "nothing to fix" sits on a lime banner). The margin stays a neutral line. The mascot is a drop of the same blue ink. Future screens (the weekly plan, reading) reuse the page, the margin line and the blue strike.

## Mascot

A drop of blue ink, the kind a fountain pen leaves on a school page (*une goutte d'encre*). It has a blue teardrop body with an ink outline and a pointed tip that can curl, two white oval eyes, short arms and two small feet, and it holds a black fountain pen with a steel nib. It is made of the notebook's own materials: blue ink, a white page, the fountain pen and, for one job, the lime highlighter. It adds no new colour, and it can't be mistaken for a bird or an owl. It is drawn in code from curves (`ios/Carnet/Design/InkDrop.swift`, shown through the `Mascot` view in `Mascot.swift`), so it stays sharp at any size and needs no image files.

The tip always keeps its curl, so the outline stays the same character. Each state changes the pose, not just the eyes, so it still reads at 32 pt. On a result, the drop sits at 84 pt beside the headline, and the line saying where the fixes came from runs the full width under both:

| Mood | When | What it does |
|---|---|---|
| writing | nothing written yet | full size under the Check button, leaning toward a blank notebook page, eyes down, pen ready |
| idle | text typed, waiting for Check | small in the header, looking at you, tip in a small curl |
| thinking | the model is running | the tip curls into a question-mark hook, a trail of three dots rises beside its head, eyes look up and drift, the pen taps (all still when Reduce Motion is on) |
| spotted | fixes found | in the header: the tip stands taller with only a small flick, eyes wide with raised brows, pen raised, a blue "!" by its head, one small hop |
| highlighting | the dictionary corrected a fact the model got wrong ("Corrected by dictionary") | in the header: the tip tall, holding up the lime highlighter, eyes on it, one small hop |
| happy | nothing flagged | full size under the sentence, eyes closed in a smile. No tick: nothing flagged is not a promise that nothing is wrong |
| asleep | Apple's on-device model is unavailable | inside the panel that gives the reason: the same drop slumped lower and wider, its curl drooping, eyes closed, feet out front, no pen, two "z" drawn by the curl |
| failed | the check didn't finish | in the header: the drop leans over, eyes are two x marks, blue ink has spilled at its feet and the pen lies dropped in front |

The hop is skipped under Reduce Motion. In dark mode the drop turns a brighter blue (#2F62F0) and one light #F2F2F2 edge runs around the whole figure, pen and highlighter included. The thinking dots, the "z" and the "!" turn light so they don't vanish. Below about 44 pt the pen, highlighter and "!" are drawn larger, the eyes grow, and the writing state gets a small page under the pen, so each state keeps one clear cue at about 25 pt.

The Listen tab uses the same drop, wearing headphones in its header, full size when there is no pack yet, and next to a scene's score (pleased at a full score, tip up and pen raised at a miss). The dictionary record shows it beside the count, holding up the highlighter.

The mascot's name is used only in code and docs. The interface never names it, so there is no made-up word on screen.

### Shortlist: the ink drop and a young moose

The ink drop is the default. A young moose is on the shortlist with the same eight moods behind the same `Mascot` view (`ios/Carnet/Design/Moose.swift`). It is pale grey with a heavy outline, flat paddle antlers with three rounded points, a long drooping nose, and the fountain pen. It holds the lime highlighter for "Corrected by dictionary". Its antlers droop when it is asleep or after a failed check, and its ears go up at a mistake. Debug builds switch between them with the launch flag `-mascot moose` or `-mascot inkdrop`. There is no setting in the app.

### Why an ink drop

The first mascot, a sparrow drawn from circles, was read as an owl by a fresh reviewer (big round eyes on an egg-shaped body). Three new directions were drawn as concept boards (see the table below): a notebook with a face on its cover label, a young moose, and an ink drop. The ink drop was picked because:

- it belongs to the notebook world the app already uses, and its colours are the palette's own (blue ink, page, pen, highlighter).
- its silhouette carries the state (a curl, a straight tip, a slump, a spill), the way strong app mascots put personality in pose and eyes and stay the same character on every screen.
- it holds the trust moment: it raises the lime highlighter exactly when the dictionary overrules the model, and the pen when it finds a mistake.
- it is a few curves, so it draws cleanly in code at every size.

The runners-up: the notebook read as a small robot with a screen for a face, and a black notebook with an elastic strap looks like one well-known brand. The moose reads instantly and is a nice Canadian link, but it is detailed (wide antlers, a long muzzle), less legible at 32 pt, and it doesn't come from the notebook world.

## Palette

Neutral base and one loud signature colour (blue ink, only for what was wrong), plus a lime highlighter used for a single job.

| Token | Light | Dark | Role |
|---|---|---|---|
| desk | #EFEFEF | #121212 | screen background |
| page | #FFFFFF | #1F1F1F | cards (notebook pages) |
| ink | #0D0D0D | #F4F4F4 | text, including the learner's own words |
| muted | #5C5C5C | #A8A8A8 | secondary text |
| pen (signature) | #1A4BDB | #4F8BFF | strike lines, corrections, a wrong answer's cross, chips (Why?, Challenge), outlined buttons, uppercase section labels, counts in My mistakes, the selected tab |
| fill | #1A4BDB | #2F62F0 | blue surfaces with white text: the header band, the main button, the "things to fix" banner, the "Correction upheld" banner |
| onFill | #FFFFFF | #FFFFFF | text on the blue fill |
| action / onAction | fill / onFill | fill / onFill | primary button (blue fill, white text) |
| disabled | #DEDEDE | #383838 | a button that can't run yet (neutral grey) |
| highlighter | #CFF24A | #CFF24A | the dictionary's colour: "Corrected by dictionary", "Your words were right", the disc behind each dictionary tick, the "nothing to fix" banner, the "Correction overturned" banner, the Dictionary record card |
| onHighlighter | #0D0D0D | #0D0D0D | text on the highlighter |
| ruling | #E2E2E2 | #333333 | the rules under the quoted sentence, lines between rows |
| margin | ink at 30% | ink at 30% | the page margin line |

Mascot colours: the drop #1A4BDB (dark #2F62F0) with an ink #111111 outline, white eyes, a black fountain pen with a #D9D9D9 steel nib, the lime #CFF24A highlighter only in the highlighting state, and a "!" in the drop's blue (#4F8BFF on the dark desk). In dark mode a #F2F2F2 edge runs around the figure. The shortlisted moose uses fur #D6D6D6 and nose #8A8A8A.

Contrast for the blue fill and lime surfaces (2026-11-30, computed): white on the blue fill 6.8 (dark 5.1), blue ink on the desk 5.9 (dark 5.8), blue ink on the page 6.8 (dark 5.1), ink on lime 15.2, the blue band against the desk 5.9 (dark 3.7, a 3 to 1 component edge).

Contrast (WCAG 2.x, computed, before the blue fill). Light: ink on desk 16.9, ink on page 19.4, muted on page 6.7, muted on desk 5.8, blue on page 6.8, white on the ink button 19.4, ink on lime 15.2, muted on the disabled grey 5.0. Dark: ink on page 15.0, muted on page 6.9, muted on desk 7.9, blue on page 5.1, ink on the light button 17.0, ink on lime 15.2, muted on the disabled grey 4.9. Every text pair passes 4.5 to 1 in both modes, so small blue text is allowed in dark mode too. The blues sit at hue 220 to 226, a true blue rather than indigo, and the dark-mode blue is saturated rather than pale so it doesn't read as periwinkle.

**Why this palette.** A neutral grey desk and white pages, one loud colour that means one thing (what was wrong), and a lime highlighter that appears only when the dictionary overrules the model. The blue is the blue ink French pupils write with, the ruled page is a Seyès exercise book, and the lime is a highlighter. There are no gradients, no purple or indigo, and no tinted "tasteful" neutrals. A single blue on neutral can read as a stock app theme, so blue never works alone: it is paired with the icon's lime, each with its own meaning, beside a heavy newspaper grotesque.

### Accepted exceptions

Both were accepted on 2026-11-22 with the blue-ink build.

- **Two meaning colours.** The house rule is one loud colour. Carnet keeps two because each one means one thing: blue marks what was wrong, lime marks where the dictionary overruled the model. Blue is kept off buttons, tabs and the margin so the two never compete for the same job.
- **The iOS system tab bar.** The floating, translucent Write / Speak / Listen bar is Apple's own iOS 26 tab bar, kept as the system draws it. Every scroll view ends with `Theme.tabBarClearance` of room so its last item clears the bar.

## Objects on the desk

A few everyday objects, drawn in code like the mascot (`ios/Carnet/Design/Props.swift`): flat fills, the same ink outline at the same weight, a light edge in dark mode. They decorate only, so they are hidden from VoiceOver and at the accessibility text sizes. No photos and no generated images.

| Object | Where | Why there |
|---|---|---|
| a metro ticket with a small bus on its blue band | beside the welcome example, "Je prends le bus." | the object the sentence is about |
| a bottle of blue ink | beside the count on the dictionary record, next to the drop holding up the highlighter | the drop's own ink |
| a paperclip | holding the top of the Dictionary record card on My mistakes | a page clipped into the notebook |
| headphones, worn by the drop | the Listen tab's header | listening practice |

## Type

- **Display, and the learner's quoted sentence:** Schibsted Grotesk, weights 560 to 900. SIL Open Font License, bundled at `ios/Carnet/Resources/Fonts/` with its licence. A heavy newspaper grotesque, picked so the app does not borrow another product's typeface. Every use goes through `.displayFont(…)` in `Theme.swift`.
- **Running English text (explanations, labels):** the iOS system text face. Recorded exception: Dynamic Type, French accents and native legibility matter more here than a second custom face.

## Layout rules

- The learner's sentence comes back on one page, marked up, with the corrected sentence under it in every result. That page carries the margin and the rules under the sentence; the Listen scene and question pages carry the margin.
- One source line under the result title says where the fixes came from: "Fixed on this iPhone by Apple's on-device model, checked against a French dictionary". With nothing flagged it says "Checked on this iPhone by Apple's on-device model", and when none of the fixes is a fact the dictionary can look up it leaves out the dictionary and the page says so.
- Each change gets a plain card. Its reason ("bus is masculine") is the largest text on the card, and under it, on the same left edge, a small line says what the dictionary found: "Matches the French dictionary", "Looked up in the French dictionary", or, on the highlighter, "Corrected by dictionary. The model said feminine." The card doesn't repeat the strike-and-replace already marked in the sentence: the fact names its word. Only a card with no fact, when there are several changes, carries a small strike-and-replace to name its change. The explain sheet uses the same fact style, and drops the model's meaning when it only repeats the lesson's.
- The model's own prose is not shown under a checked fact. A card with no fact the dictionary can check shows it under "What the model wrote (not checked)". Why? opens the longer explanation, with the model's words marked the same way.
- Content always clears the floating tab bar (`Theme.tabBarClearance` under every scroll view). My mistakes, the dictionary record and the weekly plan open from the header and hide the tab bar while they are open, like a standard iOS detail page, so it never covers their closing notes.
- Every tap target is at least 44 pt tall. The small outlined actions (Why?, Challenge, Explain this line, Another role-play, My mistakes) share one chip style: a compact outline in blue ink (white on the header band), with the tap area extended to 44 pt.
- Text follows Dynamic Type up to the largest accessibility size. At the accessibility sizes, side-by-side layouts stack: the header puts the wordmark on its own row (and stops growing at the first accessibility size, since it is pinned), the header mascot steps aside so the intro gets the full width, the Why? and Challenge buttons stack, the question-form tally stacks, and Why? and Challenge open full height. A change ("la garage le garage") is always one line of text that wraps like a sentence, never two side-by-side columns.
- Ticks for checked facts and right answers are ink. Blue marks only what was wrong. A Listen answer is marked like a teacher would: an ink tick on the right answer, a blue line and cross through a wrong pick, no boxes once answered.
- Only buttons have outlines or fills. Status lines ("Ready offline") are plain labels with an icon. The highlighter fill is used only for a fact the dictionary corrected.
- All three tabs (Write, Speak, Listen) share one header: the "Carnet" wordmark, My mistakes and "Ready offline". Debug builds open the measurement screen with a long press on the wordmark, so the header has no unexplained icon.
- A Listen pack is titled by its theme ("Class and transit") with the week under it ("Week of Nov 20"); a pack without a theme is titled by its week ("Week of Nov 18"). The model names sit in one small details line, and the next line says "Made in the cloud with Firebase AI Logic"; the Firebase project ID stays in the manifest and is never shown. The pack card on the Listen tab shows the title, the week and the scene count. "Made in the cloud, plays offline" is said once, on the pack page, since the tab's intro already says each pack downloads once and then plays with no signal. Each scene kind has its own ink icon (cart for a store, fork and knife for a restaurant, ticket for an event, bus, tram for train and métro, building for an office, scissors for a salon). The voice reads "Voice: Kore, Canadian French" on the pack page and the player, and durations use the same 0:24 format in both.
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
| mascot2-b1-moose-moods.jpg | young moose with paddle antlers, red pen, four moods | reads instantly as a moose, charming |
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

**Current look (blue ink):** `../screens/revamp/<state>-<mode>.png`, real Simulator captures (iPhone 17 Pro, iOS 26.5, status bar at 9:41 with a full battery, not charging) taken on 2026-11-22. Modes: `light`, `dark` and `xxl` (light mode at the accessibility text size Extra Extra Large). States and their Debug launch flags: `welcome` (`-showOnboarding -onboardingPage 1`), `write-empty`, `write-result` (`-simulateTurnedDown mixed`: an auxiliary fix next to "Your words were right"), `write-trust` (`-simulateTurnedDown`), `write-corrected` (`-simulateDictionaryCorrection`), `write-failed` (`-simulateCheckFailure`), `record` (`-openMistakes -openRecord YES -seedRecord`), `listen`, `speak`, `mistakes` (`-openMistakes -seedLedger`) and `mascots` (`-mascotSheet`, light and dark).

**Earlier look (red pen):** the sets below were captured before the revamp and show the red-pen colours and Gabarito.

Real Simulator captures (iPhone 17 Pro, iOS 26.5 Simulator), with Apple's on-device model running through the host. Every check result is a real check of the sentence shown, with no tool calls (the default). The unavailable, failed and dictionary-correction states are shown with debug-only launch flags. The status bar is overridden to 9:41 with a full, not charging, battery. The Listen captures use the bundled pack. The set was recaptured on 2026-11-20 after the copy and layout round (one source line, one red in dark mode, Listen as notebook pages).

| File | State |
|---|---|
| screens/mascot-moods-light.png, screens/mascot-moods-dark.png | every mascot state at 84, 46 and 28 pt (debug-only `-mascotSheet`) |
| screens/check-empty-light.png, screens/check-empty-dark.png | nothing written yet |
| screens/check-idle-light.png, screens/check-idle-dark.png | text typed, before Check |
| screens/check-loading-light.png | the model is running |
| screens/check-result-light.png, screens/check-result-dark.png | one gender fix |
| screens/check-corrected-light.png, screens/check-corrected-dark.png | the dictionary corrected the model's gender fact (debug-only `-simulateDictionaryCorrection`: a fixed model answer through the real dictionary check) |
| screens/check-auxiliary-light.png, screens/check-auxiliary-cards-light.png | an auxiliary fix and a gender fix: the top of the result, then their cards |
| screens/check-nothing-flagged-light.png, screens/check-nothing-flagged-dark.png | nothing flagged |
| screens/check-unavailable-light.png, screens/check-unavailable-dark.png | Apple's on-device model can't run |
| screens/check-failed-light.png, screens/check-failed-dark.png | the check didn't finish |
| screens/listen-packs-light.png, screens/listen-packs-dark.png | the Listen tab with this week's pack |
| screens/listen-pack-light.png | one pack's scenes |
| screens/listen-scene-light.png, screens/listen-scene-dark.png | a scene before any answer |
| screens/listen-scene-graded-light.png, screens/listen-scene-graded-dark.png | a scene with every answer right |
| screens/listen-scene-miss-light.png, screens/listen-scene-miss-dark.png | a scene with one answer wrong |
| screens/listen-explain-light.png, screens/listen-explain-dark.png | a line explained on the phone, with its grammar facts checked |

The same set for the shortlisted moose (`-mascot moose`) is in `screens/moose/`. It predates this round, so it still shows the earlier copy and colours, with the same file names: check-empty, check-loading, check-result, check-corrected, check-nothing-flagged, check-unavailable, check-failed, listen-packs, listen-scene-miss and mascot-moods, in light and dark (check-loading in light only).
