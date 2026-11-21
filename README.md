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
| Plan the week from a month of mistakes | Cloud (`gemini-4-hydrogen`, falls back to `gemini-3.5-flash-lite`; first model set by Remote Config) | Too long for the on-device context window, and the newest model plans best |
| Turn spoken task-2 questions into text | On the device (Apple `SpeechTranscriber`, `fr-CA`) | Picked by a pre-registered measurement; the voice never leaves the phone |
| Count questions, question forms, tu or vous, pace and pauses | On the device, in code | Numbers a learner can trust should not come from a model |
| Write the weekly listening scenes | Cloud (`gemini-4-hydrogen`, falls back to `gemini-3.5-flash-lite`) | Writing six natural Canadian French scenes with exam questions is a job for a large model |
| Voice the scenes in Canadian French | Cloud (`gemini-3.8-flash-tts`, `fr-CA`) | The phone has no comparable French voice |
| Play, grade and explain a missed line | On the device (Apple's model + the dictionary checker) | Works with no signal: on the subway, on a plane |
| Keep the mistake notebook | Cloud Firestore (local cache first, synced when online) under Firebase anonymous Auth | Survives closing the app, works offline, and is read in code only |

Every answer says in plain words where it ran and which model produced it ("Fixed on this iPhone by Apple Foundation Models, checked against a French dictionary", "Written by gemini-4-hydrogen, voiced by gemini-3.8-flash-tts").

## Listening: made in the cloud, played offline

The Listen tab holds a weekly pack of six short everyday Canadian scenes, like TCF listening items: a transit announcement, a café counter, a landlord's voicemail, a clinic call, a team meeting and a radio weather bulletin.

1. **Online, once a week.** `gemini-4-hydrogen` writes the scenes as JSON through Firebase AI Logic (response schema): a transcript in spoken Canadian French, two or three exam-style questions and the key lines learners miss, with English glosses. On HTTP 500/503 or a timeout it is retried once, then `gemini-3.5-flash-lite` writes the pack; the screen says which model really wrote it.
2. **Code reviews the draft.** Key lines that are not word for word in the transcript, questions with a bad answer index or repeated choices, and empty scenes are dropped and counted.
3. **Voiced in `fr-CA`.** `gemini-3.8-flash-tts` speaks each scene (if `fr-CA` were rejected the pack falls back to `fr-FR` and says so). The WAV is compressed to AAC on the phone and saved with a `manifest.json` in Application Support.
4. **Offline.** The phone plays the scene, grades the answers in code, and "Explain this line" runs on Apple's on-device model. Every grammar fact it states goes through the same dictionary checker as the writing check, and the badge says "Explained on this iPhone by Apple Foundation Models".

One pack costs at most 3 text calls and 7 speech calls. The app ships four real packs (`ios/Carnet/Resources/ListeningSeed/`, 4.5 MB), so it has something to play before it is ever online. Screens: `docs/screens/listening/`.

## Speaking: TCF task 2, ask the questions

In TCF Canada speaking task 2 the candidate asks the examiner questions to get information in an everyday role-play. The Speak tab gives a role-play card in French (a part-time job at a café, a gym membership, a study group, a library card, an apartment) and the learner asks their questions out loud or types them.

1. **Heard on the phone.** The microphone feeds Apple's on-device `SpeechTranscriber` (iOS 26, `fr-CA`). Nothing is recorded to a file or sent anywhere. Where that model isn't available, the screen says so and points to the keyboard's own dictation key.
2. **Measured by code.** How many questions; which form each uses (*est-ce que*, inversion, intonation); *tu* or *vous* against the role-play (a classmate takes *tu*, the café manager *vous*); and, for the in-app microphone only, words per minute and the longest pause, from the model's word timings. Typed or keyboard-dictated text has no timings, so those two lines are hidden, never estimated. Inversions are confirmed against the dictionary's verb forms, so *Vous avez* never counts as one.
3. **Checked like the Write tab.** The same on-device check and dictionary checker mark the grammar, and each correction goes into the mistake notebook.

**Why `SpeechTranscriber`, measured first.** Fifteen task-2 questions were synthesised with two French voices and fed in real time to three on-device engines (`eval/prereg/speaking-2026-11-21.md`). The iOS Simulator can't run any of them, so the Mac ran the same code. On the primary voice in `fr-CA`, `SpeechTranscriber` had 0.0% word errors and `DictationTranscriber` 3.1%, both under 0.1 s after the audio ended. The dictation model's errors fell on verb endings (*livrez* heard as *livrer*), which a grammar check would then blame on the learner (`eval/results/2026-11-21-speaking/`). Screens: `docs/screens/speaking/`.

## The mistake notebook: Cloud Firestore, offline first

Every correction card, every listening question answered wrong and every line you ask to have explained goes into a notebook in Cloud Firestore, under `users/{uid}/mistakes`. The same word and rule share one entry ("bus is masculine"), so its count says how often it came back.

- **Seen before.** When a new card is about a word and rule already in the notebook, the card says so: "You wrote this last week too", or "You've written this 3 times this month". Code reads the notebook and writes that line. The everyday check, "Why?", the challenge review and the listening pack never put the notebook into a prompt: in the past-mistakes test above, the on-device model copied history into its answers, so history stays in code there (a unit test checks those prompts and the model-calling files). The one exception is the weekly plan below, and only when you ask for it.
- **My mistakes.** A list reachable from the Write tab, grouped by rule (noun gender, être or avoir, verb forms, agreement, other), most frequent first.
- **Offline first.** Firestore's local cache takes each write at once and sends it when the phone is back online; the list opens from the cache with no signal. If the very first launch has no signal, the notebook waits in a file on the phone and moves into Firestore once the anonymous account exists.
- **Challenges that survive closing the app.** A challenge sent with no signal is saved under `users/{uid}/challenges` as queued. When the signal returns it runs, even if the app was closed in between; an overturned call updates its notebook entry (or is filed under "You were right").
- **Locked to its owner.** Security rules (`firestore/firestore.rules`) let only the signed-in owner read or write their own notebook and plans, check every field's type, size and allowed values, keep a challenged call fixed once sent, and deny everything else. 27 rules tests run against the Firestore emulator (`npm run test:rules`).
- **A deleted account is replaced quietly.** Firebase deletes anonymous accounts 30 days after they were created. The phone still has the old account cached, so at launch, and whenever Firestore refuses the account, the app asks Firebase whether it still exists. If it doesn't, the app signs out on the phone, starts an empty notebook and signs in again. You never see a "permission denied" error (unit-tested with a fake Firebase Auth).

Screens: `docs/screens/notebook/`.

### What's stored

- An anonymous account id that Firebase makes for this install. No name, email, phone number or sign-in with another service.
- For each mistake: the words you wrote and the fix, the rule and the word it is about, the dictionary fact shown on the card, your sentence (or the heard line), how many times it came up, and when (the last 30 times).
- For each challenge: the sentence, the fix you challenged, its reasons, and the review's result and model name.
- For each weekly plan: the plan as it was shown, which model wrote it, and how many mistakes it read.
- Nothing else. The data stays in the Firebase project's Cloud Firestore database (Toronto region) and in the app's cache on the phone. Deleting the app loses the anonymous account, and with it the way back to that notebook.
- **Anonymous accounts are deleted 30 days after they were created** (Firebase's automatic clean-up is on). After that nobody can read that account's mistake log: the security rules only let the account itself read it, and the app starts a new, empty notebook under a new account. The documents themselves are not removed by the clean-up; see "What we'll tell you" below.
- **What goes to a model.** Only when you tap "Plan my week": a summary of the last 30 days of the notebook, built in code (each rule and word, how often and how recently it came up, where, and your own short sentence, cut to 120 characters), goes to Gemini through Firebase AI Logic. Nothing else from the notebook is ever sent.

## The weekly plan: planned in the cloud, checked in code

"Plan my week" (on My mistakes) is the hybrid split's big job. A month of the notebook is too much for the on-device model, so it goes to Gemini in the cloud.

1. **A summary built in code.** For the last 30 days: one line per rule and word, with how many times it came up, how many days ago, where (writing, Listen, a review), the dictionary fact, your own latest sentence (cut to 120 characters), and whether a review said you were right. No ids, no timestamps, no account.
2. **The cloud plans.** `gemini-4-hydrogen` through Firebase AI Logic returns JSON (response schema): 3 to 5 focus items, each with a reason that cites your numbers, grammar facts, 2 or 3 practice sentences and a listening scene from the packs on the phone, plus one TCF Canada task. The first model comes from Remote Config (`hybrid_cloud_model`), so it can be swapped without a new build. After a fast server error it is retried once; after a 45 s timeout or a rate limit, `gemini-3.5-flash-lite` plans instead.
3. **Code checks the plan before you see it.** A focus must be a rule and word in your notebook (not one a review overturned). The counts shown are the notebook's, and a reason whose numbers differ is rewritten by code. Every grammar fact goes through the same dictionary checker as the writing check: wrong ones are shown corrected on the highlighter, unchecked ones are left out. Practice sentences are exercises, not facts, but a sentence that pairs a noun with an article of the other gender, uses the focus verb with the other auxiliary, or mentions family, illness or death is left out. The listening link must name a scene on the phone.
4. **It opens offline.** The plan is saved in Cloud Firestore under `users/{uid}/plans/{week}` and opens from the cache with no signal.

The screen says who planned it and what it read: "Planning with gemini-4-hydrogen… Read 25 mistakes from the last 30 days of your notebook", then "Planned in the cloud by gemini-4-hydrogen after reading 25 mistakes from 30 days", with "(fallback)" when flash-lite answered, and one line on what code changed.

**Pre-registered check (`eval/results/2026-11-20-weekly-plan/`): PASS.** With a 25-mistake daily-life notebook, 3 runs: every focus came from the notebook (13 of 13), 0 wrong grammar facts shown, every count matched the notebook, median 5.4 s. `gemini-4-hydrogen` answered none of the 3 (one timeout, two HTTP 429 on the free tier), so `gemini-3.5-flash-lite` wrote all three plans and the screen said so.

Screens: `docs/screens/plan/` (planning, the plan, and the plan opened from the cache with Firestore offline; light and dark).

## Repository layout

| Folder | What is in it |
|---|---|
| `ios/` | The SwiftUI app (firebase-ios-sdk 12.19.3, `FirebaseAILogic`) |
| `web/` | The Chrome web app (Firebase AI Logic Web SDK) |
| `lexicon/` | Build scripts, tests and the generated offline French dictionary |
| `eval/` | The test sentences, gold labels and the scorer behind the headline number |
| `firestore/` | Security rules for the mistake notebook and their emulator tests |
| `docs/` | Architecture notes and screens |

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

4. Turn on **Anonymous** under Authentication, Sign-in method, create the Cloud Firestore database, and deploy the rules: `npx firebase deploy --only firestore:rules --project <your-project>`. Debug builds launched with `-ledgerEmulator` use the Auth and Firestore emulators instead (`npx firebase emulators:start --only auth,firestore`).
5. Optional: under Remote Config, add the parameter `hybrid_cloud_model` (a Gemini model name) to choose the weekly planner's first model without a new build. Without it the app uses `gemini-4-hydrogen`.

**Lexicon, eval and rules** (Node 22.18 or later; the rules tests need Java for the Firestore emulator):

```bash
npm install                 # only for the rules tests
npm run test:rules          # Firestore security rules, in the emulator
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

- The speech numbers come from synthetic voices on a Mac, not from learners on an iPhone. The Simulator can't run Apple's speech models, and a real learner's accent and microphone will do worse than a clean synthetic voice.
- A question carried only by the rising tone counts only if the speech model writes a question mark. On short clips `SpeechTranscriber` often doesn't, so the learner may have to add "?".
- Pace and pauses come from the speech model's word timings. When it gives one time for several words, the time is split evenly between them.

- The notebook belongs to an anonymous account per install. There is no sign-in to carry it to a new phone, and deleting the app loses it.
- Firebase's 30-day clean-up deletes the anonymous account, not its Firestore documents. Once the account is gone they can't be read (the rules allow only the owner), but they stay in the database until a clean-up job removes them. Spark has no Cloud Functions, so that job isn't there yet.
- In the weekly plan, the practice sentences are written by the model. They are exercises, not facts: code leaves out a sentence that pairs a noun with an article of the other gender, uses the focus verb with the other auxiliary, or mentions family, illness or death, but it does not check every word of a sentence.
- The rule on a notebook entry is decided in code from the change and the dictionary. A change the dictionary can't explain is filed under "Other fixes" by its words, so two different wordings of the same slip can be two entries.

Other sections pending.
