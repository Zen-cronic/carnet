# App Attest for Release builds and limited-use App Check tokens (2026-11-21)

Once App Check is enforced for Firebase AI Logic, a build without a valid App Check token can't reach the models.
(Rechecked on 2026-11-24: enforcement was off in the project, so a passing call here shows the request
shape, not that the token was checked.)
Debug builds use the debug provider. Release builds (TestFlight, App Store) use App Attest, which needs
the App Attest entitlement set to `production`: App Check doesn't accept tokens from Apple's sandbox.

## What the files show

| File | What it shows |
|---|---|
| `release-archive-verification.txt` | The Release archive and its App Store Connect export: `appattest-environment = production`, signed for team LVG4WJ7M59, the export signed with an Apple Distribution certificate and a store profile (`get-task-allow = false`, `beta-reports-active = true`), no file-sharing keys, none of the Debug launch flags in the binary |
| `ping-session-tokens.json` | Debug build, iOS 26.5 Simulator, one `gemini-3.5-flash-lite` call through Firebase AI Logic with the usual cached App Check token: ok, 2,484 ms |
| `ping-limited-use-tokens.json` | The same call with `-appCheckLimitedUse YES` (a fresh limited-use token for the request): ok, 1,275 ms |

Both calls went to project `build-hybrid-ai-2026`, through the debug provider and a registered debug token.

## What is not shown yet

- No Release build has called the models. App Attest only runs on a real iPhone, so that needs the
  TestFlight build (or a Release install on the iPhone).
- Replay protection is not enforced in the console. With limited-use tokens on and replay protection
  off, a token can still be reused for its 5 minutes, as the Firebase docs describe.
- The limited-use switch ships off (Remote Config `appcheck_limited_use = false`) until a TestFlight
  build passes with it on.

## Kill test after the change

Every Firebase AI Logic instance now comes from one place (`AppCheckConfig.ai()`), including the
everyday check's, so the 20-sentence kill test was run again on the iOS 26.5 Simulator (DEBUG
`-autorunKillTest`) and scored with `npm run eval:score`: `killtest-2026-11-22T03-16-22Z.json`.
Every number matches `2026-11-21-review-fixes-2`: shown 19 / 25 caught with 0 wrong facts (tools off
and on), 0 false alarms with tools off and 2 with tools on, median 3.5 s (off) and 10.2 s (on).
