# Carnet

**[Headline number pending: wrong grammar facts stated by the on-device model, tools off vs tools on, measured on the iPhone in airplane mode.]**

French exam practice (TCF Canada, TEF, DELF) that never makes up grammar, even offline.

Carnet checks your French on the phone with Apple's on-device model through Firebase AI Logic hybrid inference. Every grammar fact the model states (noun gender, conjugation, être or avoir) is checked in code against a bundled dictionary before you see it. Long jobs, like reading a month of your mistakes and planning next week, go to Gemini in the cloud.

> Status: early build. Sections marked "pending" are filled in as each part lands.

## How the work is split

| Job | Where it runs | Why |
|---|---|---|
| Check one sentence or short answer | On the device (Apple Foundation Models via Firebase AI Logic `HybridModel`) | Small, frequent, must work offline and cost nothing |
| Grammar facts inside each explanation | The dictionary checker, in code, after the model answers | A gender or conjugation the dictionary contradicts is corrected or dropped before it is shown |
| Plan next week from a month of mistakes | Cloud (Gemini via Firebase AI Logic) | Too long for the on-device context window |
| Score a recorded speaking answer | Cloud (Gemini audio input) | Audio is not supported on the device |
| Write the weekly listening scenes | Cloud (`gemini-4-hydrogen`, falls back to `gemini-3.5-flash-lite`) | Writing six natural Canadian French scenes with exam questions is a job for a large model |
| Voice the scenes in Canadian French | Cloud (`gemini-3.8-flash-tts`, `fr-CA`) | The phone has no comparable French voice |
| Play, grade and explain a missed line | On the device (Apple's model + the dictionary checker) | Works with no signal: on the subway, on a plane |

Every answer says in plain words where it ran and which model produced it ("Fixed on this iPhone by Apple Foundation Models, checked against a French dictionary", "Written by gemini-4-hydrogen, voiced by gemini-3.8-flash-tts").

## Listening: made in the cloud, played offline

The Listen tab holds a weekly pack of six short everyday Canadian scenes, like TCF listening items: a transit announcement, a café counter, a landlord's voicemail, a clinic call, a team meeting and a radio weather bulletin.

1. **Online, once a week.** `gemini-4-hydrogen` writes the scenes as JSON through Firebase AI Logic (response schema): a transcript in spoken Canadian French, two or three exam-style questions and the key lines learners miss, with English glosses. On HTTP 500/503 or a timeout it is retried once, then `gemini-3.5-flash-lite` writes the pack; the screen says which model really wrote it.
2. **Code reviews the draft.** Key lines that are not word for word in the transcript, questions with a bad answer index or repeated choices, and empty scenes are dropped and counted.
3. **Voiced in `fr-CA`.** `gemini-3.8-flash-tts` speaks each scene (if `fr-CA` were rejected the pack falls back to `fr-FR` and says so). The WAV is compressed to AAC on the phone and saved with a `manifest.json` in Application Support.
4. **Offline.** The phone plays the scene, grades the answers in code, and "Explain this line" runs on Apple's on-device model. Every grammar fact it states goes through the same dictionary checker as the writing check, and the badge says "Explained on this iPhone by Apple Foundation Models".

One pack costs at most 3 text calls and 7 speech calls. The app ships four real packs (`ios/Carnet/Resources/ListeningSeed/`, 4.5 MB), so it has something to play before it is ever online. Screens: `docs/screens/listening/`.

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

### Tool calls on the device: measured, then dropped

- With the dictionary checker on, letting the on-device model call the dictionary tools caught no more errors (19 of 25 either way, 0 wrong facts either way) and was slower: 6.6 s against 3.4 s median on an iPhone 17 Pro, with 3 false alarms against 1.
- A tool that gives the model the learner's own past mistakes made it worse: in a pre-registered test it caught 12 of 25 against 19, with 9 false alarms against 1 (same answers on the Simulator and the iPhone; 4.4 s against 3.3 s median on the phone), because the model copied past mistakes into its answer for the new sentence (`eval/results/2026-11-18-past-mistakes/`).
- So the everyday check runs with no tool calls, followed by the dictionary checker. The dictionary tools stay in the code for a slower "show me why" path.

## Run it

**iOS** (Xcode 26.6, an Apple Intelligence iPhone on iOS 26):

1. Create a Firebase project with Firebase AI Logic (Gemini Developer API) and an iOS app with bundle id `com.kaungzinhein.carnet`, then save its `GoogleService-Info.plist` to `ios/Carnet/` (ignored by git).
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

- The listening scenes are written by a model, not recorded by people. They are reviewed in code (quotes, answer keys), not by a teacher.
- Each scene has one speaker: firebase-ios-sdk 12.19.3 has no per-turn speaker metadata for the speech model, so two-person dialogues are not voiced yet.
- In "Explain this line", only grammar facts are checked. The English notes on meaning come from the on-device model and can be wrong (on the Simulator it called the imperative *arrivez* a question); the pack's own gloss is given to the model to keep it on track.
- On a heard line the on-device model sometimes names a fact the dictionary cannot check (a word it does not hold, such as *accrochage*); those facts are shown as "not in the dictionary", never as checked.

Other sections pending.
