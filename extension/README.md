# Carnet in Chrome

The Chrome extension: a toolbar popup, a side panel, and **Check with Carnet** on selected text. What it does and how to install it: the main README, [In Chrome](../README.md#in-chrome).

| Path | What is in it |
|---|---|
| `src/model/check.ts` | The check: Firebase AI Logic, `InferenceMode.ONLY_ON_DEVICE`, Chrome's built-in model, one retry after an answer that can't be decoded |
| `src/model/prompt.ts` | The iPhone's instructions and answer schema, word for word |
| `src/gate/` | The dictionary checker, ported from `ios/Carnet/AI/AnswerChecker.swift`, `ios/Carnet/Check/CheckPresentation.swift` and `ios/Carnet/Lexicon/Lexicon.swift` |
| `src/ui/` | What the result says (`view.ts`, the iPhone's wording), the HTML (`render.ts`, every text escaped) and the blue-ink style |
| `src/background.ts` | The right-click menu; it opens the side panel and hands it the selection |
| `oracle/` | The comparison with the Swift checker: the recorded answers, the Swift checker's screens, and the script that rebuilds them |
| `eval/` | The recorded Chrome runs and the held-out sentences behind Chrome's numbers |
| `scripts/` | The bundle check (no remote code), Chrome's scorer and the packager |

```bash
npm install
cp src/firebase-config.example.ts src/firebase-config.local.ts   # then paste your Firebase web app's config
npm test            # checker tests, card and model-state tests, replay of the Swift comparison
npm run typecheck
npm run build       # dist/, then checks it for remote code
npm run oracle      # macOS with Xcode: compiles the Swift checker and compares again
npm run package     # release/carnet-chrome-extension-<commit>.zip
```

Load `dist/` from `chrome://extensions` (Developer mode, Load unpacked).
