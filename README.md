# Carnet

**[Headline number pending: wrong grammar facts stated by the on-device model, tools off vs tools on, measured on the iPhone in airplane mode.]**

French exam practice (TCF Canada, TEF, DELF) that never makes up grammar, even offline.

Carnet checks your French on the phone with Apple's on-device model through Firebase AI Logic hybrid inference. The model has to look up every grammar fact (noun gender, conjugation, être or avoir) in a bundled dictionary, and the app checks those facts again in code. Long jobs, like reading a month of your mistakes and planning next week, go to Gemini in the cloud.

> Status: early build. Sections marked "pending" are filled in as each part lands.

## How the work is split

| Job | Where it runs | Why |
|---|---|---|
| Check one sentence or short answer | On the device (Apple Foundation Models via Firebase AI Logic `HybridModel`) | Small, frequent, must work offline and cost nothing |
| Grammar facts inside each explanation | Dictionary tools the on-device model must call | The model may not state a gender or conjugation it did not look up |
| Plan next week from a month of mistakes | Cloud (Gemini via Firebase AI Logic) | Too long for the on-device context window |
| Score a recorded speaking answer | Cloud (Gemini audio input) | Audio is not supported on the device |

Every answer shows which model produced it (ON-DEVICE or CLOUD, with the model name).

## Repository layout

| Folder | What is in it |
|---|---|
| `ios/` | The SwiftUI app (firebase-ios-sdk 12.19.3, `FirebaseAILogic`) |
| `web/` | The Chrome web app (Firebase AI Logic Web SDK) |
| `lexicon/` | Build scripts, tests and the generated offline French dictionary |
| `eval/` | The test sentences, gold labels and the scorer behind the headline number |
| `docs/` | Architecture notes |

## Proof table

Pending. Measured on 20 learner-style sentences with 25 planted errors. Every gold fact is checked against the published lexicon (Lexique 3.83), not against our own judgement.

| Measure | Tools off | Tools on |
|---|---|---|
| Wrong grammar facts stated | pending | pending |
| Planted errors caught (of 25) | pending | pending |
| Median latency per sentence | pending | pending |

## Run it

**iOS** (Xcode 26.6, an Apple Intelligence iPhone on iOS 26):

1. Create a Firebase project with Firebase AI Logic (Gemini Developer API) and an iOS app with bundle id `dev.zencronic.carnet`, then save its `GoogleService-Info.plist` to `ios/Carnet/` (ignored by git).
2. `open ios/Carnet.xcodeproj` (the project is generated from `ios/project.yml` with XcodeGen), pick your team under Signing & Capabilities, and run on the phone.
3. Debug builds use the App Check debug provider: register the token the app prints, or set `AppCheckDebugToken` in the scheme's environment.

**Lexicon and eval** (Node 22.18 or later, no dependencies):

```bash
npm test                    # lexicon and scorer tests
npm run eval:check-gold     # confirm every gold fact against the lexicon
npm run eval:score -- eval/results/simulator-2026-11-16/b-verb-table-tool.json
```

**Web**: see `web/README.md`.

## Why firebase-ios-sdk 12.19.3

Carnet pins firebase-ios-sdk 12.19.3 because it is the last release where Firebase AI Logic itself runs Apple's on-device Foundation Models model and falls back to Gemini in the cloud (`HybridModel`). Version 13 removed that path, and its Foundation Models integration (cloud Gemini only) needs Xcode 27 and iOS 27.

## Data and licences

- App code: Apache-2.0 (`LICENSE`).
- Dictionary data: see `lexicon/LICENSE-DATA`.

## What we'll tell you before you find it

Pending.
