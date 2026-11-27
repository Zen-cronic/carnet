# Carnet web

Two capability checks for Chrome, written while choosing platforms. They are not an app. Carnet in Chrome is the extension in `../extension/`. Vite + TypeScript, no framework. All model calls go through Firebase AI Logic (`firebase/ai`), with App Check on.

## Set up

1. Install: `npm install` (from this `web/` folder).
2. Firebase config: copy `src/firebase-config.example.ts` to `src/firebase-config.local.ts` and paste the values printed by
   `npx firebase-tools apps:sdkconfig WEB <your web app id> --project <your project id>`.
   The local file is ignored by git.
3. App Check debug token for local runs: generate a UUID v4, register it with
   `npx firebase-tools appcheck:debugtokens:create <uuid> --app <your web app id> --no-save-local --project <your project id>`,
   then put it in `.env.local` (ignored by git):

   ```
   VITE_APPCHECK_DEBUG_TOKEN=<uuid>
   ```

   Without it, the App Check SDK prints a new debug token in the browser console for you to register.
4. Optional for production builds: `VITE_RECAPTCHA_ENTERPRISE_SITE_KEY=<site key>` in `.env.local`, with the same key registered for the web app in App Check.

## Run

- `npm run dev` serves on http://localhost:4863.
- `npm run typecheck` checks types.

## Checks

Two small pages test what the platform can do before the app depends on it. Each has a "Run check" button and prints a JSON report.

| Page | What it tests |
|---|---|
| `checks/tts.html` | One plain text call, then one French text-to-speech call (`responseModalities: ["AUDIO"]`, `fr-FR`) |
| `checks/ondevice.html` | Chrome's built-in model through hybrid inference (`ONLY_ON_DEVICE`, then `PREFER_ON_DEVICE`) with a JSON schema as `responseConstraint` |

Run them in a browser and save the report to `checks/results/`:

```
npm run check:tts
npm run check:ondevice -- --chrome --headed --user-data-dir <empty folder>
```

`--chrome` uses the installed Google Chrome instead of Playwright's Chromium. Saved reports never include the API key or the debug token.
