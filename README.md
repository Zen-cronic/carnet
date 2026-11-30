# Carnet

French exam practice for TCF Canada, TEF and the DELF: write, listen, read and speak on your iPhone or in Chrome. AI fixes your French, and a dictionary checks every rule first.

**[Demo video](https://youtu.be/AJJLr5fJb44)** | **[Website](https://build-hybrid-ai-2026.web.app/)** | **[iPhone app on TestFlight](https://testflight.apple.com/join/BXrdGrGA)** | **[Chrome extension](https://github.com/Zen-cronic/carnet/releases/tag/chrome-extension-v0.1.0)**

**The AI said *arriver* takes *avoir*. The dictionary said *être*.** Apple's on-device model corrects your French on the iPhone, with or without a signal, and a French dictionary inside the app checks the grammar rules it states before you see them. When they disagree, the dictionary wins, and the screen says so: "arriver takes être in the passé composé. Corrected by dictionary. The model said avoir." (*Le bus a arrivé à la gare à huit heures.*, `eval/results/2026-11-22-why-tools-off/`).

**0 wrong grammar facts shown on 20 test sentences, where Apple's on-device model on its own stated 3. 19 of 25 planted errors caught, 3.3 s median per sentence, on an iPhone 17 Pro with no network call. The model answered 19 of the 20 sentences: 1 call failed (s18, one of the 3 correct sentences, a decoding failure after one retry)** ([accuracy test fixed in advance](#proof-table); a Debug build installed from Xcode on 2026-11-22, `eval/results/2026-11-22-guards-cx1/`).

In Chrome the same check runs on the computer, on Chrome's built-in model: 23 of 25 planted mistakes caught and 0 wrong facts shown in one run ([In Chrome](#in-chrome)).

Carnet is for learners preparing for TCF Canada and TEF Canada, the French tests Immigration, Refugees and Citizenship Canada accepts for immigration and citizenship, and for the DELF.

A **grammar fact** here is one of four claims a model makes about a word: a noun's gender, être or avoir in the passé composé, a verb form, or a past participle's agreement. Each one the model lists with a correction is looked up in code in a French dictionary bundled in the app (built from Lexique 3.83): corrected or removed when the dictionary disagrees, and marked "Not checked. This word isn't in the dictionary." when the word isn't in it. In the model's explanation sentences, only gender and être-or-avoir claims about the changed words are looked up. Jobs the phone can't do (reading a month of your mistakes, reviewing a correction you challenge, a Canadian French voice) go to Gemini in the cloud through Firebase AI Logic.

![How Carnet checks your French: Apple Foundation Models checks the sentence on the iPhone, a French dictionary in the app confirms, corrects or removes the gender and verb facts it states before the screen shows it, and the Challenge review, the weekly plan and the listening packs run in the cloud through Firebase AI Logic; in Chrome, the same check and dictionary gate run on Gemini Nano on the computer](docs/architecture.png)

Every number here, its data and how to recompute it: [FACTS.md](FACTS.md); `npm test` recomputes the headline from the recorded iPhone run. How each feature works and the tests behind each choice: [docs/technical.md](docs/technical.md).

## Gallery

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/gallery/01-thumbnail.png" alt="A live check on the iPhone: la bus struck through, and its rule looked up in a French dictionary before you see it."><br>A live check on the iPhone: la bus struck through, and its rule looked up in a French dictionary before you see it.</td>
    <td width="50%" valign="top"><img src="docs/gallery/02-try-it.png" alt="Try it in 60 seconds: five one-tap steps. Each says what ran on the iPhone and what ran in the cloud."><br>Try it in 60 seconds: five one-tap steps. Each says what ran on the iPhone and what ran in the cloud.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/gallery/03-words-right.png" alt="Prepared example, labelled in the app: the model called salle masculine, the dictionary turned the change down."><br>Prepared example, labelled in the app: the model called salle masculine, the dictionary turned the change down.</td>
    <td width="50%" valign="top"><img src="docs/gallery/04-challenge.png" alt="Live cloud reviews: a prepared wrong correction reversed, a right one kept. In a fixed 10-case test: 5 of 5 reversed, 5 of 5 kept."><br>Live cloud reviews: a prepared wrong correction reversed, a right one kept. In a fixed 10-case test: 5 of 5 reversed, 5 of 5 kept.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/gallery/05-speak.png" alt="TCF speaking task 2: say or type your questions. Code counts them, their forms and tu or vous; grammar is checked on the phone."><br>TCF speaking task 2: say or type your questions. Code counts them, their forms and tu or vous; grammar is checked on the phone.</td>
    <td width="50%" valign="top"><img src="docs/gallery/06-listen.png" alt="Scenes written by gemini-4-hydrogen and voiced in Canadian French by Gemini TTS; they play and are graded on the phone, no signal needed."><br>Scenes written by gemini-4-hydrogen and voiced in Canadian French by Gemini TTS; they play and are graded on the phone, no signal needed.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/gallery/07-record.png" alt="The dictionary record (prepared example counts) beside the 20-sentence test, where Apple's model alone stated 3 wrong grammar facts."><br>The dictionary record (prepared example counts) beside the 20-sentence test, where Apple's model alone stated 3 wrong grammar facts.</td>
    <td width="50%" valign="top"><img src="docs/gallery/08-plan.png" alt="My mistakes (a prepared example notebook) and Plan my week: Gemini plans from a summary built in code, and code checks the plan."><br>My mistakes (a prepared example notebook) and Plan my week: Gemini plans from a summary built in code, and code checks the plan.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/gallery/09-onboarding.png" alt="Pick TCF Canada, TEF Canada or the DELF and a level, then see what works with no signal and what needs one."><br>Pick TCF Canada, TEF Canada or the DELF and a level, then see what works with no signal and what needs one.</td>
  </tr>
</table>

## Where each feature runs (Firebase AI Logic inference modes)

Your writing stays on the device when it can; jobs that need a month of data, audio or a large model go to the cloud. The grammar facts any model states, on the device or in the cloud, go through the same dictionary checker (`ios/Carnet/AI/AnswerChecker.swift`) before they are shown.

| Feature | Inference mode | Model | Why this mode | Code |
|---|---|---|---|---|
| Check one sentence | **ONLY_ON_DEVICE** with Apple Intelligence on: Apple's model alone (`.systemModel()`), no tool calls, structured output | Apple Foundation Models | Works offline, costs nothing, and your writing stays on the phone. If the model can't answer a text, a button offers to check it in the cloud (**ONLY_IN_CLOUD**, the model in the next row); nothing is sent without the tap | `ios/Carnet/AI/SentenceChecker.swift`, `ios/Carnet/Views/CheckView.swift` |
| Check one sentence, on an iPhone without Apple Intelligence | **PREFER_IN_CLOUD**: a `HybridModel`, Gemini first and Apple's model second | `gemini-3.5-flash-lite` (Remote Config `check_cloud_model`) | Apple's model isn't there; the screen says the cloud checked it | same files, route `cloudFirst` |
| Check one sentence, in Chrome | **ONLY_ON_DEVICE** through the Firebase AI Logic Web SDK, then the same checker in TypeScript. No cloud route | Gemini Nano, Chrome's built-in model | The sentence stays on the computer | `extension/src/model/check.ts`, `extension/src/gate/` |
| "Why?" on one change, explain a missed listening line | **ONLY_ON_DEVICE**, no tool calls | Apple Foundation Models | Offline, about 2 s. With the dictionary tools it was 3 times slower, and the dictionary never got to correct the model on screen | `ios/Carnet/Check/WhyExplainer.swift`, `ios/Carnet/Listening/LineExplainer.swift` |
| Speak: hear a TCF task-2 question, then check it | On the device, outside Firebase AI Logic: Apple's `SpeechTranscriber` (`fr-CA`); code counts the questions, their forms and tu or vous; then the same check | Apple speech model, Apple Foundation Models | The voice is never recorded or sent; the engine was picked by a test planned in advance | `ios/Carnet/Speaking/SpeechEngine.swift`, `ios/Carnet/Speaking/QuestionMeasures.swift` |
| Plan the week from a month of mistakes | **ONLY_IN_CLOUD**, response schema; the screen says "(fallback)" | Asks `gemini-4-hydrogen` first and `gemini-3.5-flash-lite` when hydrogen is unavailable; flash-lite wrote every plan in our recorded runs (Remote Config `hybrid_cloud_model`, `fast_model`) | Too long for the on-device context window | `ios/Carnet/Plan/WeeklyPlanner.swift`, `ios/Carnet/Plan/PlanGate.swift` |
| Challenge a correction | **ONLY_IN_CLOUD**, response schema | `gemini-3.5-flash-lite`; `gemini-4-hydrogen` only when flash-lite can't settle it. Flash-lite settled all 10 recorded cases, so the second opinion hasn't run in a recorded test (Remote Config `fast_model`, `review_model`) | It reviews the phone's correction, not your text, and a dictionary fact settles it, not the bigger model | `ios/Carnet/Check/CallReviewer.swift` |
| Write the weekly listening scenes | **ONLY_IN_CLOUD**, response schema | Asks `gemini-4-hydrogen` first and `gemini-3.5-flash-lite` when hydrogen is unavailable; hydrogen wrote the four packs that ship in the app (Remote Config `scene_model`, `fast_model`) | Six natural Canadian French scenes with exam questions need a large model | `ios/Carnet/Listening/PackCloud.swift` |
| Voice the scenes | **ONLY_IN_CLOUD** | `gemini-3.8-flash-tts`, `fr-CA` (Remote Config `tts_model`) | The phone has no comparable French voice; the audio is saved and plays offline | `ios/Carnet/Listening/PackCloud.swift` |

Every answer says where it ran and which model produced it, for example "Fixed on this iPhone by Apple's on-device model, checked against a French dictionary" or "Planned in the cloud by gemini-3.5-flash-lite (fallback)".

## Built with Firebase

| Tag | Firebase product | What it does for the learner | Where in the code | Where to see it |
|---|---|---|---|---|
| firebase-ai-logic | Firebase AI Logic: Apple's on-device model, a `HybridModel` on iPhones without Apple Intelligence, and in Chrome the Web SDK with Chrome's built-in model | Checks what you write or say and explains "Why?" on the phone, offline and free; checks French in Chrome on the computer | `ios/Carnet/AI/SentenceChecker.swift`, `ios/Carnet/Check/WhyExplainer.swift`, `extension/src/model/check.ts` | The Write tab's source line, with the signal off |
| gemini-4-hydrogen, gemini-3.5-flash-lite | Firebase AI Logic, Gemini with response schemas and a fallback model | Plans your week, reviews a correction you challenge, writes the listening scenes | `ios/Carnet/Plan/WeeklyPlanner.swift`, `ios/Carnet/Check/CallReviewer.swift`, `ios/Carnet/Listening/PackCloud.swift` | The plan, the Challenge sheet, the pack page |
| gemini-tts | Firebase AI Logic, `gemini-3.8-flash-tts` (`fr-CA`) | Voices the scenes in Canadian French; they play offline | `ios/Carnet/Listening/PackCloud.swift` | Listen tab |
| cloud-firestore | Cloud Firestore, offline persistence and security rules | Your mistake notebook, queued challenges and plans, on the phone and synced | `ios/Carnet/Ledger/FirestoreLedgerStore.swift`, `firestore/firestore.rules` | My mistakes, with the signal off |
| firebase-authentication | Firebase Authentication, anonymous | A private notebook with no sign-up; every cloud AI call waits for the sign-in first | `ios/Carnet/Ledger/LedgerAccount.swift`, `ios/Carnet/Setup/CloudSignIn.swift` | No login screen |
| firebase-app-check | Firebase App Check (App Attest in Release, the debug provider in Debug) | Every cloud model request asks for a token, so the project can require that requests come from the Carnet app. Enforcement is not on yet (see Security) | `ios/Carnet/Setup/AppCheckConfig.swift` | Firebase console, App Check |
| firebase-remote-config | Firebase Remote Config | Every cloud model name and the Challenge order change without an app update | `ios/Carnet/Setup/CloudModelConfig.swift`, `remoteconfig.template.json` | Firebase console, Remote Config |
| firebase-performance-monitoring | Performance Monitoring trace `hybrid_inference` on every AI call, tagged with the feature, where it ran and the model | On-device and cloud latency per feature, side by side | `ios/Carnet/Setup/AITrace.swift` | Firebase console, Performance |

Not used, on purpose: Analytics, Crashlytics and Cloud Storage. Firebase Hosting serves only the website in `site/`. The project runs on the free Spark plan with billing off.

## In Chrome

Carnet's sentence check also runs as a Chrome extension (`extension/`). Type a French sentence in the toolbar popup, or select French on any page, right-click and choose **Check with Carnet**. Chrome's built-in model, Gemini Nano, corrects it on your computer through Firebase AI Logic (`InferenceMode.ONLY_ON_DEVICE`), and the iPhone's dictionary checker, ported to TypeScript, decides what you see. The cards read as they do on the iPhone.

- **On this computer only.** No cloud fallback; nothing you type is sent anywhere. If Chrome's model can't run, the extension says so and checks nothing; if it isn't downloaded yet, the extension offers the download and shows its progress.
- **What it needs:** desktop Chrome 138 or later with its built-in model, on a computer that meets Chrome's requirements for it. We tested Chrome 158 on a MacBook.
- **The same checker.** On all 1,737 recorded model answers, the TypeScript port gives the same checked answer and screen as the iPhone's Swift code (`npm run oracle` in `extension/`).
- **No App Check in the extension.** Its web provider loads a remote reCAPTCHA script, which a Manifest V3 extension may not run, and the on-device route never asks for a token.

**Chrome's numbers, measured on their own** (one run on 2026-11-26, Chrome 158 on a MacBook, the prompt and checker the extension ships; answers in `extension/eval/runs/chrome-2026-11-26.jsonl`, recomputed by `npm test`): On 80 correct sentences it hadn't seen, 5 got a card it shouldn't have (the iPhone gate's bar was 2); 0 wrong facts shown; 23 of 25 planted mistakes caught; all on the device; median 2.6 s.

**Talk about this page.** Click Carnet and choose **Talk about this page** (or right-click, or Alt+Shift+C). Carnet reads your selection, or the page's main text, and the side panel opens a chat about it on Chrome's built-in model (`ONLY_ON_DEVICE`): ask what a word means, get quizzed, or practise talking about it by typing. French you write goes through the same check and cards; the chat's own replies are **not** checked by the dictionary, and each says so. The page is read only when you ask (`activeTab`) and goes only to the model on the computer. The numbers above cover the sentence check only.

**Install** (no Chrome Web Store listing): download `carnet-chrome-extension-<version>.zip` from [Releases](https://github.com/Zen-cronic/carnet/releases) and unzip it; open `chrome://extensions`, turn on **Developer mode** and click **Load unpacked**; pin Carnet, type a sentence and press **Check**. To build it yourself: in `extension/`, `npm install`, copy `src/firebase-config.example.ts` to `src/firebase-config.local.ts` with your Firebase web app's config, then `npm run build` and load `extension/dist`.

## Proof table

The accuracy test, fixed in advance: the 20 sentences, their expected answers and the scorer were committed (1f6a815, 2026-11-16) before the first result was recorded. 25 planted errors (11 gender, 7 conjugation, 4 être or avoir, 3 agreement) and 3 correct sentences (`eval/killtest/sentences.json`); every expected fact is checked against Lexique 3.83 (`npm run eval:check-gold`). The baseline is Apple's on-device model with the same prompt, before the dictionary checker. Scored with `npm run eval:score`.

| Measure | Apple's on-device model alone | What Carnet shows (after the dictionary checker) |
|---|---|---|
| Wrong grammar facts stated | 3 | **0** |
| Planted errors caught (of 25) | 19 | **19** |
| False alarms on the 3 correct sentences | 1 | 1 on the iPhone on 11-18; **0** since (iPhone 2026-11-22, twice, the second time on the current build) |
| Median time per sentence, iPhone 17 Pro | 3.3 s | **3.3 s** (the checker takes under a millisecond) |
| Sentences the model answered (of 20) | 19 | **19** (the checker adds no failures) |

- The 3 wrong facts the model stated on its own: *devoirs* and *parents* called feminine, and an agreement fact that gave the infinitive *trouver*. The checker corrected or removed each one.
- s18 ended in a decoding failure after one retry, so the 0 false alarms shown were counted on the other 2 correct sentences.
- The checker rules on facts, not on which words the model changes, so it doesn't raise the catch count: the 6 planted errors the model misses stay missed.
- Earlier runs, the tool-call and "Why?" tests behind these choices: [docs/technical.md](docs/technical.md#accuracy-test-run-history).

## Run it

**iOS** (Xcode 26.6, an Apple Intelligence iPhone on iOS 26):

1. Create a Firebase project with Firebase AI Logic (Gemini Developer API) and an iOS app with bundle id `com.kaungzinhein.carnet`, then save its `GoogleService-Info.plist` to `ios/Carnet/` (ignored by git).
2. `open ios/Carnet.xcodeproj` (generated from `ios/project.yml` with XcodeGen), pick your team under Signing & Capabilities, and run on the phone.
3. Debug builds use the App Check debug provider: register the token the app prints, or set `AppCheckDebugToken` in the scheme's environment.
4. Turn on **Anonymous** under Authentication, create the Cloud Firestore database, and deploy the rules: `npx firebase deploy --only firestore:rules --project <your-project>`. Debug builds launched with `-ledgerEmulator` use the Auth and Firestore emulators instead.
5. Optional: `npx firebase deploy --only remoteconfig --project <your-project>`. Every value in `remoteconfig.template.json` equals the app's built-in default.

**Lexicon, eval and rules** (Node 22.18 or later; the rules tests need Java):

```bash
npm install                 # only for the rules tests
npm run test:rules          # Firestore security rules, in the emulator
npm test                    # lexicon, scorer and README-claim tests
npm run eval:check-gold     # confirm every gold fact against the lexicon
npm run eval:score -- eval/results/simulator-2026-11-16/b-verb-table-tool.json
```

**Chrome extension**: in `extension/`, `npm test`, `npm run typecheck`, `npm run build`. **Web**: see `web/README.md`.

## Security

Mapped to Firebase AI Logic's security and production checklists. Only what is done is marked done. No API key, App Check debug token or service-account file is in this repository.

| Checklist item | Status in Carnet |
|---|---|
| App Check token on every Firebase AI Logic request | **Built, not enforced yet.** Every `FirebaseAI` instance is made in `AppCheckConfig`, and a source test checks that no other file makes one. Release builds use App Attest with the `production` entitlement (`eval/results/2026-11-21-app-attest/`); App Attest in Release isn't claimed as working until a TestFlight build's requests show as verified |
| App Check enforced on Firebase AI Logic | **Not yet.** A console switch, to be turned on once TestFlight requests show as verified. Until then the project answers requests that carry no token |
| Limited-use App Check tokens (replay protection) | **Built, off by default** (Remote Config `appcheck_limited_use`) |
| API key restricted to the app | Not yet |
| Sign-in guard before cloud AI calls | **Built.** Every cloud AI call waits for the install's anonymous account (`ios/Carnet/Setup/CloudSignIn.swift`); on-device calls never wait. With no signal the wait ends within 10 s as "offline" |
| Require signed-in users for AI requests | Not yet (a console switch) |
| Firestore locked down | **Done**: only the signed-in owner can read or write their own notebook; every field's type, size and allowed values are checked (`npm run test:rules`) |
| Model names changeable without a new build | **Done** for every cloud model, through Remote Config (`ios/Carnet/Setup/CloudModelConfig.swift`) |
| Monitoring | **Done in code**: a Performance Monitoring trace on every AI call. Firebase AI monitoring in the console is not on yet |
| Budget alerts and spend caps | Not needed: the Spark plan with billing off can't be charged |
| What goes to a model | Your sentences go to Apple's on-device model only, unless it can't answer one and you tap "Check it in the cloud instead". "Plan my week" sends a code-built summary of the notebook to Gemini; a challenge sends the one sentence and change. The Chrome extension sends nothing off the computer |

### What's stored

- An anonymous account id per install; no name, email or phone number.
- Your mistakes (your words, the fix, the rule and the dictionary fact), your challenges and your weekly plans, in Cloud Firestore (Toronto region) and the app's cache. Nothing else.
- **Anonymous accounts are deleted 30 days after they were created** (Firebase's automatic clean-up is on). After that nobody can read that account's notebook, and the app starts a new, empty one.

## Data and licences

- App code: Apache-2.0 (`LICENSE`).
- Dictionary data: see `lexicon/LICENSE-DATA`.

## What we'll tell you before you find it

- On the free tier, `gemini-4-hydrogen` rarely answers. It takes 20 requests a day for the whole Firebase project, and it timed out on long answers in our runs. The app still asks it first for plans and scenes and the screen names the model that answered. What it did in our recorded runs: it wrote all four listening packs that ship in the app (2026-11-20, `ios/Carnet/Resources/ListeningSeed/*/manifest.json`) and answered 4 of the 10 challenge reviews of `eval/results/2026-11-20-var-challenge/`; it answered none of the 39 calls after that: 3 weekly plans (`eval/results/2026-11-20-weekly-plan/`), 24 review calls (`eval/results/2026-11-21-var-latency/`) and 12 thinking-level calls (`eval/results/2026-11-21-thinking-level/`). Every plan and every review in those runs came from flash-lite.
- The listening scenes are written by a model and reviewed in code, not by a teacher. Each has one speaker.
- The speech numbers come from synthetic voices on a Mac, not from learners on an iPhone.
- **Your notebook starts again empty 30 days after Carnet made your anonymous account** (at the first launch with a signal). There is no sign-in to carry it to a new phone, and deleting the app loses it. The old documents stay in the database, unreadable, until a clean-up job removes them; Spark has no Cloud Functions, so that job isn't there yet.
- The weekly plan's practice sentences are written by the model. Code leaves out some wrong ones, but it does not check every word.
- The on-device model sometimes "fixes" words that were right. The check screen puts your own words back where a change is no grammar fix (the rules are in [docs/technical.md](docs/technical.md#more-limits)), but other changes still reach the screen.
- In Chrome, the checker still lets some changes to correct words through. The 5 cards on correct sentences in the run above: *une librairie* → *cette librairie*, an added *toujours*, *un thé* → *du thé*, *j'ai rencontré une amie* → *rencontrée* (which is wrong French), and *leur téléphone* → *leurs téléphones*. The Swift checker shows the same five, so the gaps are in the checker, not in the port.
- In Chrome, the page chat's replies can be wrong; only the French you write is checked. "Why?", Challenge, the notebook, listening, speaking and the weekly plan are iPhone only.
