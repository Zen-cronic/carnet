# Carnet in Chrome: design

The extension uses the iPhone app's look (`docs/design/DIRECTION.md`): a French school notebook written in blue ink. A grey desk, white pages with a margin line, the learner's mistakes struck through in blue with the fix beside them, and a lime highlighter where the dictionary overruled the model. The ink-drop mascot from the app reacts to each check. Every style lives in `src/ui/style.css`; markup is built in `src/ui/render.ts`, `src/ui/chat-view.ts` and the three HTML shells.

## Colour

Neutral base, blue ink as the loud colour, lime as the second colour. The hex values match `ios/Carnet/Design/Theme.swift`.

| Token | Light | Dark | Used for |
|---|---|---|---|
| `--desk` | #EFEFEF | #121212 | page background |
| `--page` | #FFFFFF | #1F1F1F | notebook pages: input, results, cards, chat messages |
| `--ink` | #0D0D0D | #F4F4F4 | text, focus rings |
| `--muted` | #5C5C5C | #A8A8A8 | secondary text |
| `--ruling` | #E2E2E2 | #333333 | rules under the quoted sentence, dividers |
| `--pen` | #1A4BDB | #4F8BFF | blue ink: struck words, fixes, the "!" by the mascot |
| `--fill` | #1A4BDB | #2F62F0 | blue surfaces with white text: the header band, the main button, the "fixes found" banner, the download bar, the mic while it records |
| `--highlighter` | #CFF24A | #CFF24A | lime: the dictionary's overrules, the "nothing to fix" banner, the disc behind each dictionary tick |
| `--action` / `--on-action` | ink / white | light / ink | the selected tab and the selected chat mode |
| `--drop` / `--drop-line` | #1A4BDB / #111111 | #2F62F0 / #F2F2F2 | the mascot's body and outline |

Contrast (WCAG 2.x, computed): white on the blue fill 6.8 (dark 5.1), ink on lime 15.2, blue ink on the page 6.8 (dark 5.1), muted on the page 6.7 (dark 6.9), the blue fill against the desk 5.9 (dark 3.7, a 3:1 component edge). Focus rings are ink, 2.5 px, 2 px off the control, so they read on the desk, the page and the blue fill.

No purple, no gradients used as decoration, no glow or blur. Blue and lime each keep a meaning: blue is where something was wrong or what to do next, lime is where the dictionary had the last word or nothing needs fixing.

## Type

- **Display, and the learner's French:** Schibsted Grotesk (bundled, OFL), 560 to 900. Wordmark 22/900, titles 26/900, the result headline 30/900, the quoted sentence 21/560 on ruled lines, facts 21/800.
- **Running English text, labels and buttons:** Atkinson Hyperlegible Next (bundled, OFL), 400 and 700. Body 15, meta 13, small labels 12. A legibility face, so accents and similar letters (l, I, 1) stay distinct in both languages.
- Both fonts ship in `public/fonts/` with their licences. No font or script is loaded from the network.

## Layout

- **Popup:** 380 px wide. Header band, "Check your French" with a one-line description, the input page, the result, then "Talk about this page" and "Open the side panel" side by side at equal width, and the right-click hint.
- **Side panel:** follows Chrome's panel width, checked at 320 and 600 px. Content stops growing at 640 px. Header band, then the two tabs ("Check French", "Talk about this page") as a segmented control. The selected tab is ink, so blue stays for the main action and the outcome.
- Gutters 16 px. Pages have a 10 px radius and no shadow.
- Pill buttons that start a left-aligned row sit 4 px past the text edge (set on the row, so wrapped pills line up too).

## Components

| Component | Markup | Notes |
|---|---|---|
| Header | `header.bar` > `img`, `.wordmark`, `p.where` (laptop icon + "Runs on this computer") | The status is a plain label with an icon, never an outlined pill: only buttons get outlines |
| Tabs | `nav.panel-tabs[role=tablist]` > `button.panel-tab[role=tab]`, `.is-active` + `aria-selected` | Active tab is ink |
| Input page | `form.page-input` > `textarea`, `.actions` | Margin line 16 px in from the left edge. No resize grip: the text box grows with its text. The page takes a thin outline while the text box has focus |
| Buttons | `button.primary` (blue fill, one per view), `button.secondary` (ink outline at 60%) | 44 px tall at least. Disabled: grey fill, muted text. Buttons in an `.actions` row share the row evenly and go full width when they wrap |
| Model state | `section.availability.state-<state>` > mascot (idle before the download, thinking while it downloads, asleep when the model can't run), `.availability-text` > `h2`, `p`, `.progress[role=progressbar]`, `button[data-action=download]` | Progress fill is the blue fill |
| Checking | `p.checking` | The thinking mascot is drawn before it (`public/mascot/thinking-*.svg`) |
| Error | `section.error[role=alert]` > mascot (failed), `p` | The Check button is the retry |
| Details | `details.details` > `summary` | "Show" or "Hide" on the right says it opens |
| Result | `section.result[aria-live=polite]` > `.result-head` (`h2.headline` + mascot), `p.source`, `.page` (`p.sentence` with `s.wrong`, `b.right`, `mark.kept`; `.corrected`), `article.card.mistake-card`, `article.card.upheld-card`, `details.details` | The headline and source line sit on a banner: blue when there is something to fix, lime when there is nothing to fix |
| Fact | `.fact` (`.is-corrected`, `.is-removed`) > `p.fact-text`, `p.fact-label.mark-<mark>` | The rule is the largest text on the card. A dictionary tick sits on a lime disc. A dictionary correction puts the rule on the highlighter |

### Mascot

`src/ui/mascot.ts` draws the app's ink drop as inline SVG (`mascot(mood, size)`, always `aria-hidden`). Moods: `idle`, `happy` (nothing flagged), `spotted` (fixes found, blue "!"), `highlighting` (the dictionary overruled the model: it holds up the lime highlighter), `thinking` (dots rise, pen taps), `asleep` (the model can't run), `failed` (ink spilled). `resultMood()` in `render.ts` picks the mood from the result. On the blue banner the drop is a lighter blue (#4F8BFF) with a white outline and a white "!". Under `prefers-reduced-motion` the thinking dots and pen stay still.

## Page chat

Structure (from `src/ui/chat-view.ts` and `sidepanel.html`; ids are what `chat-panel.ts` binds, keep them):

```
main#chat-pane[role=tabpanel]
  h1, p.lede
  #chat-status            model state, same .availability component
  #chat-page > .chat-page.card > p.small-label ("Talking about <host>"), p.chat-page-title, p.muted
  .actions.chat-actions > button#chat-reread.secondary, label.chat-screen > input#chat-screen
  .actions.chat-modes#chat-modes > button.secondary.chat-mode[data-mode][aria-pressed]
  #chat-log.chat-log[aria-live=polite]
    .chat-msg.chat-user > p, p.chat-meta ("Said aloud, written down on this computer")
    .chat-msg.chat-check > p.chat-meta, section.result (the check's own result, smaller)
    .chat-msg.chat-reply.card > p.chat-reply-text, p.chat-meta (the "not checked by the dictionary" label), button.chat-read
    .chat-msg.chat-thinking > p.checking
    .chat-msg.chat-note > p.muted
  form#chat-form.page-input.chat-form > textarea#chat-input, .actions > button#chat-send.primary, button#chat-mic.secondary.mic[aria-pressed]
  p.foot
```

- The learner's own French is a notebook page with the margin line, like the check's input. The model's replies sit on the desk, not on a page, with their source label moved above the text and a laptop icon, so a reply never looks like checked French.
- A check inside the chat reuses the result component at a smaller size (headline 20, mascot 44), without the banner. When there is nothing to fix it shows only the headline, the source line and the note, since the learner's sentence is just above it.
- Mode buttons are chips. The selected one is ink.
- The message form is docked at the bottom of the panel as a full-width bar on the desk with a hairline top rule, with no notebook margin, so it never looks like a sent message. The text box inside it is a white field. A 190 px scroll padding keeps the newest message clear of the bar.
- Speak can be turned off with one flag: set `data-speak="off"` on the side panel's `<body>` in `sidepanel.html`. That hides the mic button and the voice note, and nothing else changes.
- The mic button shows a microphone icon (`public/icons/mic.svg`, drawn with a CSS mask in the current text colour) and turns to the blue fill while recording (`aria-pressed="true"`).

## Motion

- A result or chat message fades in over 0.2 s, ease-out. No zoom, no slide, no stagger. In the chat only the message just added fades (`.chat-msg.is-new`, removed when the fade ends); messages already shown are never redrawn, so the log never blanks or dims at a new turn.
- The thinking mascot's dots rise in turn (1.2 s loop) and its pen taps (0.6 s).
- The download progress bar eases its width over 0.3 s.
- `prefers-reduced-motion: reduce` turns every one of these off.

## Accessibility

- Every text pair passes 4.5:1 in both modes, and controls pass 3:1 against what is next to them.
- Visible focus on every button, tab, summary and text box. Everything is reachable by keyboard. Ctrl or Cmd + Enter checks.
- Results and the chat log are `aria-live="polite"`. The marked sentence carries a spoken version in `aria-label`.
- Tap targets are at least 40 px (44 px for main buttons).

## Checks

`npm test`, `npm run typecheck` and `npm run build` (with `check-bundle`). The design lint's settings are in `extension/.design-lint.json`. Its only allowances are French quotation marks in parsing code.
