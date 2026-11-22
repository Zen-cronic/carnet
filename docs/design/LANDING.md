# Carnet landing page

The website in `site/` uses the app's notebook look from `DIRECTION.md`. It is plain HTML, CSS and one small script, with no build step.

## Who it is for and what it has to do

A French learner preparing for TCF Canada, TEF Canada or the DELF, and a judge seeing Carnet for the first time. In the first screen they should understand three things: you write French on your iPhone, each mistake is marked like a teacher would, and every gender and verb rule it shows you is checked against a French dictionary first, even offline. The page also says plainly that a mistake can still slip through (19 of 25 caught in the test).

## Look

- **Ground and pages.** The grey desk (#EDEDED, dark #1E1E1E) is the page background, and content sits on white notebook pages (#FFFFFF, dark #2A2A2A). The quoted sentences have the red margin line, as in the app.
- **One loud colour.** The red pen (#D7261E, dark #DD3329) marks wrong words, the fix, the margin line and the main button. Small text is never red: in dark mode red on the page is 3.1 to 1, so red is used only for large bold text and marks.
- **The highlighter** (#FAC609) appears only where the dictionary overruled the model: the "Your words were right" section.
- **The red margin marks the marked pages.** Only the pages where something is marked or checked carry the red margin line: the hero sentence, the "Your words were right" example, the test results and "Stored in your notebook". Every other block is a plain white card on the desk, and the Listen row is a full-width white band.
- **Type.** Gabarito (SIL Open Font License, the same file the app bundles, converted to WOFF2) for headings, quoted French, figures and buttons. Running text uses the platform's text face, the same exception the app records for its explanations.
- **The ink drop.** `site/tools/draw-mascot.mjs` redraws the mascot as SVG from the app's own drawing code, at full size: `writing`, `idle`, `thinking`, `spotted`, `highlighting`, `happy`, `asleep`, `failed`. It leads the first screen at full size, and each section uses the mood that matches it: spotted next to a marked mistake, the highlighter next to the dictionary's correction, happy beside 0 wrong facts, thinking beside the cloud jobs.
- **Real screens.** Every phone shows a real app capture from `docs/design/screens/`, `docs/screens/` or the trust-card captures, with the app's dark capture in dark mode where one exists. Each feature shows one phone plus a close-up of its key panel (`assets/screens/crop-*.webp`), cut from the full-resolution capture so its text stays readable on a phone.
- **Section shapes.** The four app features use three shapes: copy beside a phone with the close-up laid over its edge (Write, and mirrored for My mistakes), a heading row over one wide page (Speak), and a full-width centred page (Listen).

## Motion

Only marks that explain the product move, once, when they come into view: the red strike draws through the wrong words (0.45 s) and the fix appears (0.2 s), the highlighter sweeps behind "salle is feminine" (0.6 s), the red bar for the model's 3 wrong facts grows from its baseline (0.9 s), and the mascot hops once as in the app. Easing is `cubic-bezier(.16, 1, .3, 1)`. With Reduce Motion on, or without JavaScript, everything is shown in its finished state. There is no zoom, parallax or fade-up on sections.

## Patterns studied

Real product sites in four groups, looked at in a browser at 1440 wide on 2026-11-21:

| Kind of site | What we took | What we left |
|---|---|---|
| A character-led iPhone app | One neutral grey ground for the whole page, the character on the first screen, short heavy two-line headings, real phones beside each heading, one dark pill button | Its rounded face, its background graphic, its colours |
| A consumer hardware product | Very large heavy statements, one clear focal object per section | Its photography, its colour bands and its yellow |
| A business data product | A head-to-head comparison of counts as the proof, a strike through the old way that draws on scroll | Its dark theme, its yellow-green, its glows |
| Two language-learning apps | The mascot acting out each section, a footer built as a solid block with a large wordmark and link columns, a questions list that opens in place | Their green and blue, their illustration style |

## Copy rules kept

Plain words, no coined labels, no semicolons or middle dots in visible text, no zero-padded numbers, no arrow glyphs on links, daily-life French examples only, and every claim matches `README.md`.

## Placeholders for the owner

- The TestFlight link: every "Get it on TestFlight" button points to `#get`, carries `data-placeholder="testflight"` and shows a quiet "Link coming" tag. Set the real URL and remove the tag.
- The GitHub link: the "Source code on GitHub" button and the footer links carry `data-placeholder="github"`. The test-result buttons already point at the repository's `eval/results/` folders and work once it is public.
- The maker's note: the "From the maker" card holds `[PLACEHOLDER — the maker's own words]`.

## Preview and deploy

```bash
python3 -m http.server 5317 --bind 127.0.0.1 --directory site
```

`firebase.json` has a `hosting` block that serves `site/` (screenshots and tools are left out). It has not been deployed. To publish: `npx firebase deploy --only hosting --project <your-project>`.

Screenshots of the page at 1440 and 390 wide, light and dark, are in `site/screens/`.
