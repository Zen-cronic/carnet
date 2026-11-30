# Carnet

French exam practice for TCF Canada, TEF and the DELF: write, listen, read and speak on your iPhone or in Chrome. AI fixes your French, and a dictionary checks every rule first.

**[Website](https://build-hybrid-ai-2026.web.app/)** | **[iPhone app on TestFlight](https://testflight.apple.com/join/BXrdGrGA)** | **[Chrome extension](https://github.com/Zen-cronic/carnet/releases/tag/chrome-extension-v0.1.0)**

**The AI said *arriver* takes *avoir*. The dictionary said *être*.** Apple's on-device model corrects your French on the iPhone, with or without a signal, and a French dictionary inside the app checks the grammar rules the model states before you see them. When they disagree, the dictionary wins, and the screen says so: "arriver takes être in the passé composé. Corrected by dictionary. The model said avoir." (*Le bus a arrivé à la gare à huit heures.*, `eval/results/2026-11-22-why-tools-off/`).

**0 wrong grammar facts shown on 20 test sentences, where Apple's on-device model on its own stated 3. 19 of 25 planted errors caught, 3.3 s median per sentence, on an iPhone 17 Pro with no network call. The model answered 19 of the 20 sentences: 1 call failed (s18, one of the 3 correct sentences, a decoding failure after one retry)** ([accuracy test fixed in advance](#proof-table); a Debug build installed from Xcode on 2026-11-22, `eval/results/2026-11-22-guards-cx1/`).

Carnet is for learners preparing for the French exams used in Canada and France: TCF Canada (Test de connaissance du français pour le Canada) and TEF Canada (Test d'évaluation de français), which Immigration, Refugees and Citizenship Canada accepts as proof of French for immigration and citizenship, and the DELF (Diplôme d'études en langue française).

Carnet checks your French on the phone with Apple's on-device model through Firebase AI Logic. In this README a **grammar fact** is one of four claims a model makes about a word: a noun's gender, whether a verb takes être or avoir in the passé composé, a conjugated verb form, or a past participle's agreement. Each grammar fact the model lists with a correction is looked up in code in a French dictionary bundled in the app (built from Lexique 3.83) before you see it: corrected or removed when the dictionary disagrees, and marked "Not checked. This word isn't in the dictionary." when the word isn't in it. In the model's own explanation sentences, only gender and être-or-avoir claims about the words being changed are looked up; the rest of the explanation is shown as the model wrote it. Jobs the phone can't do, like reading a month of your mistakes, refereeing a correction you challenge or voicing Canadian French, go to Gemini in the cloud through Firebase AI Logic.

The same check also runs in Chrome, as an extension, on Chrome's built-in model and with the same dictionary checker, and there you can also talk about the French on any web page ([In Chrome](#in-chrome)).

![How Carnet checks your French: Apple Foundation Models checks the sentence on the iPhone, a French dictionary in the app confirms, corrects or removes the gender and verb facts it states before the screen shows it, and the Challenge review, the weekly plan and the listening packs run in the cloud through Firebase AI Logic; in Chrome, the same check and dictionary gate run on Gemini Nano on the computer](docs/architecture.png)

Every number in this README, its data and how to recompute it: [FACTS.md](FACTS.md). The headline above is recomputed from the recorded iPhone run by `npm test`.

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

## How the work is split: inference mode per feature

Each feature has a chosen Firebase AI Logic inference mode. Your own writing stays on the phone when it can; jobs that need a month of data, audio or a large model go to the cloud. The grammar facts any model states, on the phone or in the cloud, go through the same dictionary checker (`ios/Carnet/AI/AnswerChecker.swift`) before they are shown, with the limits above.

| Feature | Inference mode (Firebase AI Logic terms) | Model | Why this mode | Code |
|---|---|---|---|---|
| Check one sentence | **ONLY_ON_DEVICE** when Apple Intelligence is on: the app runs Apple's on-device model alone (`.systemModel()`), with no tool calls, then the dictionary checker | Apple Foundation Models | Small and frequent; works offline, costs nothing, and the learner's writing stays on the phone. If Apple's model can't answer a text (an incomplete answer even after a retry, a declined text, a text too long for it), a button offers to check that text in the cloud with the model below; nothing is sent without the tap, and the cloud check has no fallback to the phone | `ios/Carnet/AI/SentenceChecker.swift`, route chosen in `ios/Carnet/Views/CheckView.swift` |
| Check one sentence, on an iPhone without Apple Intelligence | **PREFER_IN_CLOUD**: a `HybridModel` asks Gemini first, and Apple's model second if it becomes ready | `gemini-3.5-flash-lite` (Remote Config `check_cloud_model`) | Apple's model isn't there, so the cloud does the check; the screen says so | same files, route `cloudFirst` |
| Check one sentence, in Chrome (the extension) | **ONLY_ON_DEVICE** through the Firebase AI Logic Web SDK, then the same dictionary checker, ported to TypeScript. No cloud route: if Chrome's model can't run, nothing is checked and the panel says so | Gemini Nano, Chrome's built-in model | Free, and the sentence stays on the computer. A learner reading French on a web page checks it where they read it | `extension/src/model/check.ts`, `extension/src/gate/` |
| "Why?" on one change | **ONLY_ON_DEVICE**, with no tool calls, then the dictionary checker rules on the gender and être-or-avoir facts the explanation states; a wrong gender or auxiliary is shown corrected on the highlighter | Apple Foundation Models | Works offline and answers in about 2 s. Measured: with the dictionary tools it was 3 times slower and the dictionary never got to correct the model on screen | `ios/Carnet/Check/WhyExplainer.swift` |
| Hear a spoken TCF task-2 question | On the device, outside Firebase AI Logic: Apple's `SpeechTranscriber` (`fr-CA`) | Apple speech model | Picked by a measurement whose plan was written down before it ran (`eval/plans/speaking-2026-11-21.md`); the voice is never recorded to a file or sent anywhere | `ios/Carnet/Speaking/SpeechEngine.swift` |
| Count questions, question forms, tu or vous, pace and pauses | No model: code | none | Numbers a learner can trust should not come from a model | `ios/Carnet/Speaking/QuestionMeasures.swift` |
| Check the grammar of what you said | The same as "Check one sentence" (ONLY_ON_DEVICE, or PREFER_IN_CLOUD without Apple Intelligence), then the dictionary checker | Apple Foundation Models | Your spoken words stay on the phone like your writing | `ios/Carnet/Views/SpeakView.swift`, `ios/Carnet/AI/SentenceChecker.swift` |
| Explain a missed listening line | **ONLY_ON_DEVICE**, then the dictionary checker | Apple Foundation Models | Works with no signal: on the subway, on a plane | `ios/Carnet/Listening/LineExplainer.swift` |
| Plan the week from a month of mistakes | **ONLY_IN_CLOUD**, response schema; falls back to the fast model, and the screen says "(fallback)" | Asks `gemini-4-hydrogen` first and `gemini-3.5-flash-lite` when hydrogen is unavailable; flash-lite wrote every plan in our recorded runs (Remote Config `hybrid_cloud_model`, `fast_model`) | Too long for the on-device context window | `ios/Carnet/Plan/WeeklyPlanner.swift`, `ios/Carnet/Plan/PlanGate.swift` |
| Challenge a correction | **ONLY_IN_CLOUD**, response schema; the fast model first, the newest only as a second opinion | `gemini-3.5-flash-lite`; `gemini-4-hydrogen` only when flash-lite can't settle it. Flash-lite settled all 10 recorded cases of the current order, so the second opinion hasn't run in a recorded test (Remote Config `fast_model`, `review_model`) | The cloud reviews the call; the dictionary decides. It reviews the phone's correction, not your text, and a dictionary fact settles it, not the bigger model | `ios/Carnet/Check/CallReviewer.swift`, `ios/Carnet/Check/CallReview.swift` |
| Write the weekly listening scenes | **ONLY_IN_CLOUD**, response schema; falls back to the fast model | Asks `gemini-4-hydrogen` first and `gemini-3.5-flash-lite` when hydrogen is unavailable; hydrogen wrote the four packs that ship in the app (Remote Config `scene_model`, `fast_model`) | Six natural Canadian French scenes with exam questions need a large model | `ios/Carnet/Listening/PackCloud.swift`, `ios/Carnet/Listening/PackBuilder.swift` |
| Voice the scenes | **ONLY_IN_CLOUD** | `gemini-3.8-flash-tts`, `fr-CA` (Remote Config `tts_model`) | The phone has no comparable French voice; the audio is saved and plays offline | `ios/Carnet/Listening/PackCloud.swift` |
| Keep the mistake notebook | No model: Cloud Firestore, local cache first, under Firebase anonymous Auth | none | Survives closing the app, works offline, and is read in code only | `ios/Carnet/Ledger/`, `firestore/firestore.rules` |

Why the everyday check doesn't use the `HybridModel` when Apple Intelligence is on: in firebase-ios-sdk 12.19.3 a `HybridModel` falls back to the cloud on any on-device error, so a learner's sentence could leave the phone without them knowing, and the app's own retry (one seeded retry after a decoding failure) would be replaced by a cloud call. Choosing the on-device model directly keeps the sentence on the phone and keeps the measured accuracy above unchanged.

Every answer says in plain words where it ran and which model produced it ("Fixed on this iPhone by Apple's on-device model, checked against a French dictionary", "Written by gemini-4-hydrogen, voiced by gemini-3.8-flash-tts" on the shipped listening packs, "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary", and "Planned in the cloud by gemini-3.5-flash-lite (fallback) after reading 25 mistakes from 30 days" when hydrogen was unavailable).

## Built with Firebase

| Tag | Firebase product | What it does for the learner | Where in the code | Where to see it |
|---|---|---|---|---|
| firebase-ai-logic | Firebase AI Logic, Apple's on-device model; in Chrome, the Web SDK with Chrome's built-in model (`ONLY_ON_DEVICE`) | Checks each sentence you write or say, explains "Why?" and explains missed listening lines on the phone, offline and free. In Chrome, checks a sentence you type or select on a page, on the computer | `ios/Carnet/AI/SentenceChecker.swift`, `ios/Carnet/Check/WhyExplainer.swift`, `ios/Carnet/Listening/LineExplainer.swift`, `extension/src/model/check.ts` | Write tab: "Fixed on this iPhone by Apple's on-device model, checked against a French dictionary", with the signal off. In Chrome: "Fixed on this computer by Gemini Nano in Chrome, checked against a French dictionary" |
| firebase-ai-logic | Firebase AI Logic `HybridModel` (Gemini first, Apple's model second) | The same check on iPhones without Apple Intelligence | `ios/Carnet/AI/SentenceChecker.swift` (route `cloudFirst`) | The source line names `gemini-3.5-flash-lite` |
| gemini-4-hydrogen, gemini-3.5-flash-lite | Firebase AI Logic, Gemini in the cloud with response schemas and a fallback model | Plans your week from 30 days of mistakes, referees a correction you challenge, writes the weekly listening scenes. Hydrogen is asked first for plans and scenes and wrote the shipped packs; flash-lite reviews challenges and answers whenever hydrogen is unavailable, which on the free tier is most of the time (see "What we'll tell you") | `ios/Carnet/Plan/WeeklyPlanner.swift`, `ios/Carnet/Check/CallReviewer.swift`, `ios/Carnet/Listening/PackCloud.swift` | "Planned in the cloud by …", the Challenge sheet, the pack page "Written by …" |
| gemini-tts | Firebase AI Logic, `gemini-3.8-flash-tts` (`fr-CA`) | Voices the scenes in Canadian French; they play offline | `ios/Carnet/Listening/PackCloud.swift`, `ios/Carnet/Listening/PackBuilder.swift` | Listen tab |
| cloud-firestore | Cloud Firestore, offline persistence and security rules | Your mistake notebook, queued challenges and plans, on the phone and synced | `ios/Carnet/Ledger/FirestoreLedgerStore.swift`, `firestore/firestore.rules` | My mistakes with the signal off; `npm run test:rules` (27 tests) |
| firebase-authentication | Firebase Authentication, anonymous | A private notebook with no sign-up; every cloud AI call waits for the sign-in first | `ios/Carnet/Ledger/LedgerAccount.swift`, `ios/Carnet/Setup/CloudSignIn.swift` | "What's stored" below |
| firebase-app-check | Firebase App Check (debug provider in Debug builds, App Attest in Release, production environment) | Every cloud model request asks App Check for a token (the debug provider in Debug builds, App Attest in Release), so the project can require that requests come from the Carnet app. Enforcement is not on yet (see Security) | `ios/Carnet/Setup/AppCheckConfig.swift`, `ios/Carnet/Carnet-Release.entitlements` | Firebase console, App Check |
| firebase-remote-config | Firebase Remote Config | Every cloud model name (the weekly plan, the listening scenes, the check's cloud model, the Challenge review, the fast model behind each fallback and the speech model), `gemini-4-hydrogen`'s thinking level, the cloud-check button and the limited-use App Check token switch can change without an app update | `ios/Carnet/Setup/CloudModelConfig.swift`, `remoteconfig.template.json` | Firebase console, Remote Config |
| firebase-performance-monitoring | Firebase Performance Monitoring custom trace `hybrid_inference` on every AI call, tagged `feature`, `inference_source` (on_device, in_cloud, failed), `model`, `route`, `fallback` | Shows on-device and cloud latency per feature side by side; Firebase AI monitoring sees only the cloud calls | `ios/Carnet/Setup/AITrace.swift` | Firebase console, Performance, Custom traces |

Not used, on purpose: Analytics and Crashlytics (nothing a learner sees would change), and Cloud Storage (no files to store). Firebase Hosting serves only the website in `site/`, which uses no Firebase SDK. Cloud Functions and every model that needs the Blaze plan are out: the project runs on the free Spark plan with billing off.

## In Chrome

Carnet's sentence check also runs as a Chrome extension (`extension/`). Type or paste a French sentence in the toolbar popup, or select French on any web page, right-click and choose **Check with Carnet**: the side panel opens with the result. Chrome's built-in model, Gemini Nano, corrects the sentence on your computer through Firebase AI Logic (`InferenceMode.ONLY_ON_DEVICE`), and the iPhone's dictionary checker, ported to TypeScript, decides what you see. The cards read as they do on the iPhone: your words struck through with the fix beside them, the rule, and what the dictionary found ("Matches the French dictionary", "Corrected by dictionary. The model said …", "Your words were right").

- **On this computer only.** The extension has no cloud fallback and nothing you type is sent anywhere. If Chrome's model can't run, the extension says so and checks nothing. If Chrome hasn't downloaded the model yet, the extension offers a download button and shows its progress (Chrome downloads Gemini Nano from Google once).
- **What it needs:** desktop Chrome 138 or later, with its built-in model, on a computer that meets Chrome's requirements for it (Windows, macOS or Linux, with enough memory and free disk space). We tested it on Chrome 158 on a MacBook.
- **No App Check in the extension.** App Check's web provider loads a reCAPTCHA script from Google, and a Manifest V3 extension may not run code from the network. The on-device route never asks App Check for a token (only cloud requests do), and the extension makes no cloud request. The build is checked for remote code before it is packaged (`extension/scripts/check-bundle.ts`).
- **The same checker, byte for byte.** On all 1,737 recorded model answers, the TypeScript port gives the same checked answer, dictionary report and screen as the iPhone's Swift code. `npm run oracle` in `extension/` compiles the Swift checker from `ios/Carnet/` and compares; `npm test` replays the comparison.

**Chrome's numbers, measured on their own** (one run on 2026-11-26, Chrome 158 on a MacBook, the prompt and checker the extension ships; answers in `extension/eval/runs/chrome-2026-11-26.jsonl`, recomputed by `npm test`): On 80 correct sentences it hadn't seen, 5 got a card it shouldn't have (the iPhone gate's bar was 2); 0 wrong facts shown; 23 of 25 planted mistakes caught; all on the device; median 2.6 s.

**Talk about this page.** Click the Carnet icon and choose **Talk about this page**, or right-click a page and choose **Talk about this page with Carnet** (shortcut Alt+Shift+C). Carnet reads the text you selected, or the page's main text without its menus and link lists, cut to fit the on-device model, and the side panel opens a chat about it: ask what a sentence, word or form means, have it quiz you on the page, or practise talking about it in French.
- **What checks what.** French you write in the chat goes through the same sentence check and dictionary checker first, and the same cards appear in the chat. The chat's own replies come from Chrome's built-in model through Firebase AI Logic (`ONLY_ON_DEVICE`, a multi-turn chat with the page text in its instructions) and are **not** checked by the dictionary; each one says so ("Answer from Chrome's on-device model, not checked by the dictionary"). The numbers above cover the sentence check only. The chat has no measured number.
- **On this computer.** Chrome lets an extension read a tab only after you click its icon, its right-click item or its shortcut on that tab (`activeTab`), so Carnet asks for no access to your sites and reads a page only when you ask. The page text stays in the browser's session memory and goes only to the model on the computer. An optional "Include what's on screen" adds a picture of the visible page as an image input.
- **Voice input is off.** Chrome's on-device speech recognition missed the bar we set before measuring it (`extension/eval/voice/`), so the Speak button is hidden; you type your French. **Read aloud** uses a French voice installed on the computer, never a network voice.

**Install** (no Chrome Web Store listing):

1. Download `carnet-chrome-extension-<version>.zip` from this repository's [Releases](https://github.com/Zen-cronic/carnet/releases) and unzip it.
2. Open `chrome://extensions`, turn on **Developer mode** (top right), click **Load unpacked** and pick the unzipped folder.
3. Pin Carnet from the puzzle-piece menu, click it, type a sentence and press **Check**. Or select French on a page, right-click, **Check with Carnet**. To talk about a page, click Carnet and choose **Talk about this page**.

To build it yourself: in `extension/`, `npm install`, copy `src/firebase-config.example.ts` to `src/firebase-config.local.ts` with your Firebase web app's config, then `npm run build` and load `extension/dist`.

## Listening: made in the cloud, played offline

The Listen tab holds a weekly pack of six short everyday Canadian scenes, like TCF listening items: a transit announcement, a café counter, a landlord's voicemail, a clinic call, a team meeting and a radio weather bulletin.

1. **Online, once a week.** The app asks `gemini-4-hydrogen` to write the scenes as JSON through Firebase AI Logic (response schema): a transcript in spoken Canadian French, two or three exam-style questions and the key lines learners miss, with English glosses. On HTTP 500/503 or a timeout it is retried once; on a rate limit or after the retry, `gemini-3.5-flash-lite` writes the pack, and the pack page says "(backup model)". The four packs that ship in the app were written by `gemini-4-hydrogen` on the first try (each pack's `manifest.json` records the model and every attempt).
2. **Code reviews the draft.** Key lines that are not word for word in the transcript, questions with a bad answer index or repeated choices, and empty scenes are dropped and counted.
3. **Voiced in `fr-CA`.** `gemini-3.8-flash-tts` speaks each scene (if `fr-CA` were rejected the pack falls back to `fr-FR` and says so). The WAV is compressed to AAC on the phone and saved with a `manifest.json` in Application Support.
4. **Offline.** The phone plays the scene, grades the answers in code, and "Explain this line" runs on Apple's on-device model. The grammar facts it states go through the same dictionary checker as the writing check, and the badge says "Explained on this iPhone by Apple's on-device model".

One pack costs at most 3 text calls and 7 speech calls. The app ships four real packs (`ios/Carnet/Resources/ListeningSeed/`, 4.5 MB), so it has something to play before it is ever online. Screens: `docs/screens/listening/`.

## Speaking: TCF task 2, ask the questions

In TCF Canada speaking task 2 the candidate asks the examiner questions to get information in an everyday role-play. The Speak tab gives a role-play card in French (a part-time job at a café, a gym membership, a study group, a library card, an apartment) and the learner asks their questions out loud or types them.

1. **Heard on the phone.** The microphone feeds Apple's on-device `SpeechTranscriber` (iOS 26, `fr-CA`). Nothing is recorded to a file or sent anywhere. Where that model isn't available, the screen says so and points to the keyboard's own dictation key.
2. **Measured by code.** How many questions; which form each uses (*est-ce que*, inversion, intonation); *tu* or *vous* against the role-play (a classmate takes *tu*, the café manager *vous*); and, for the in-app microphone only, words per minute and the longest pause, from the model's word timings. Typed or keyboard-dictated text has no timings, so those two lines are hidden, never estimated. Inversions are confirmed against the dictionary's verb forms, so *Vous avez* never counts as one.
3. **Checked like the Write tab.** The same on-device check and dictionary checker mark the grammar, and each correction goes into the mistake notebook.

**Why `SpeechTranscriber`, measured first.** Fifteen task-2 questions were synthesised with two French voices and fed in real time to three on-device engines (`eval/plans/speaking-2026-11-21.md`). The iOS Simulator can't run any of them, so the Mac ran the same code. On the primary voice in `fr-CA`, `SpeechTranscriber` had 0.0% word errors and `DictationTranscriber` 3.1%, both under 0.1 s after the audio ended. The dictation model's errors fell on verb endings (*livrez* heard as *livrer*), which a grammar check would then blame on the learner (`eval/results/2026-11-21-speaking/`). Screens: `docs/screens/speaking/`.

## The mistake notebook: Cloud Firestore, offline first

Every correction card, every listening question answered wrong and every line you ask to have explained goes into a notebook in Cloud Firestore, under `users/{uid}/mistakes`. The same word and rule share one entry ("bus is masculine"), so its count says how often it came back.

- **Seen before.** When a new card is about a word and rule already in the notebook, the card says so: "You wrote this last week too", or "You've written this 3 times this month". Code reads the notebook and writes that line. The everyday check, "Why?", the challenge review and the listening pack never put the notebook into a prompt: in the past-mistakes test above, the on-device model copied history into its answers, so history stays in code there (a unit test checks those prompts and the model-calling files). The one exception is the weekly plan below, and only when you ask for it.
- **My mistakes.** A list reachable from the Write tab, grouped by rule (noun gender, être or avoir, verb forms, agreement, other), most frequent first.
- **Dictionary record.** A card at the top of My mistakes counts what the check screen showed on this iPhone: checks run, how many ran on the phone, grammar facts the dictionary confirmed, facts the model got wrong that the dictionary fixed, and changes turned down so your words stayed, with the last 5 of each kind. Code counts them; no model writes these numbers. The counts are kept in a file on the phone and never sent; the challenge counts are read from the notebook in Firestore. Below them it shows the measured results from the proof table below, read from files shipped inside the app. Screens: `docs/screens/record/`.
- **Offline first.** Firestore's local cache takes each write at once and sends it when the phone is back online; the list opens from the cache with no signal. If the very first launch has no signal, the notebook waits in a file on the phone and moves into Firestore once the anonymous account exists.
- **Challenges that survive closing the app.** A challenge sent with no signal is saved under `users/{uid}/challenges` as queued. When the signal returns it runs, even if the app was closed in between; a reversed correction updates its notebook entry (or is filed under "You were right").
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
3. **Code checks the plan before you see it.** A focus must be a rule and word in your notebook (not one a review reversed). The counts shown are the notebook's, and a reason whose numbers differ is rewritten by code. Every grammar fact goes through the same dictionary checker as the writing check: wrong ones are shown corrected on the highlighter, unchecked ones are left out. Practice sentences are exercises, not facts, but a sentence that pairs a noun with an article of the other gender, uses the focus verb with the other auxiliary, or mentions family, illness or death is left out. The listening link must name a scene on the phone.
4. **It opens offline.** The plan is saved in Cloud Firestore under `users/{uid}/plans/{week}` and opens from the cache with no signal.

The screen says who planned it and what it read: "Planning with gemini-4-hydrogen…" and "Read 25 mistakes from the last 30 days of your notebook"; "gemini-4-hydrogen was busy, so gemini-3.5-flash-lite is planning." when it falls back; then "Planned in the cloud by gemini-3.5-flash-lite (fallback) after reading 25 mistakes from 30 days" (no "(fallback)" when hydrogen answers), and one line on what code changed.

**Check with its pass mark written down before the run (`eval/plans/weekly-plan-2026-11-20.md`, `eval/results/2026-11-20-weekly-plan/`): PASS.** With a 25-mistake daily-life notebook, 3 runs: every focus came from the notebook (13 of 13), 0 wrong grammar facts shown, every count matched the notebook, median 5.4 s. `gemini-4-hydrogen` answered none of the 3 (one timeout, two HTTP 429 on the free tier), so `gemini-3.5-flash-lite` wrote all three plans and the screen said so.

Screens: `docs/screens/plan/` (planning, the plan, and the plan opened from the cache with Firestore offline; light and dark).

## Challenge a correction: a cloud referee, checked in code

Every correction card has a Challenge button. The phone made the call offline; a challenge asks a cloud model to referee that one change.

1. **The fast model first.** `gemini-3.5-flash-lite` reviews the change through Firebase AI Logic (response schema): the correction should stay, should be reversed, or it is unsure, with the facts that decide it.
2. **The newest model as a second opinion.** Only when the first review is unsure, fails the dictionary check or doesn't come back, `gemini-4-hydrogen` is asked once (20 s limit). This path is covered by unit tests with a scripted model; it hasn't run in a recorded live test, because flash-lite settled every case.
3. **Code decides.** The grammar facts in the review go through the dictionary checker. A review reverses the correction only with a fact the dictionary confirms; a review that relies on a fact the dictionary corrects or removes, or on a word it doesn't know, is shown as inconclusive and the call stays.
4. **Offline, it waits.** A challenge sent with no signal is saved in Cloud Firestore and runs when the phone is back online, even after the app was closed.

The order above was chosen by a test of three orders on the same 10 cases, its pass marks written down before it ran (`eval/plans/var-latency-2026-11-21.md`, `eval/results/2026-11-21-var-latency/`): 5 of 5 wrong corrections reversed (the app says "Correction overturned"), 5 of 5 right corrections kept ("Correction upheld"), 0 wrong facts shown, 0.9 s median. The earlier test of the review itself, with `gemini-4-hydrogen` asked first (`eval/results/2026-11-20-var-challenge/`), reversed 4 of 5 wrong corrections and kept 5 of 5 right ones with 0 wrong facts; hydrogen answered 4 of the 10 cases and flash-lite the other 6.

## Repository layout

| Folder | What is in it |
|---|---|
| `ios/` | The SwiftUI app (firebase-ios-sdk 12.19.3, `FirebaseAILogic`) |
| `extension/` | The Chrome extension: popup, side panel, right-click check and page chat, the dictionary checker ported to TypeScript, its tests and the comparison with the Swift checker |
| `web/` | Two capability checks for Chrome's on-device model and Gemini speech (Firebase AI Logic Web SDK); not an app |
| `lexicon/` | Build scripts, tests and the generated offline French dictionary |
| `eval/` | The test sentences, gold labels and the scorer behind the headline number |
| `firestore/` | Security rules for the mistake notebook and their emulator tests |
| `docs/` | The architecture diagram (source `docs/architecture/architecture.html`, rendered by `docs/architecture/render.mjs`), the design direction and screens |

## Proof table

The accuracy test, fixed in advance: the 20 sentences, their expected answers and the scorer were committed (1f6a815, 2026-11-16) before the first result was recorded. 20 learner-style sentences with 25 planted errors (11 gender, 7 conjugation, 4 être or avoir, 3 agreement) and 3 correct sentences (`eval/killtest/sentences.json`). Every gold fact is checked against the published lexicon (Lexique 3.83), not against our own judgement (`npm run eval:check-gold`). The baseline is Apple's on-device model asked plainly, with the same prompt, before the dictionary checker. Scored with `npm run eval:score`.

| Measure | Apple's on-device model alone | What Carnet shows (after the dictionary checker) |
|---|---|---|
| Wrong grammar facts stated | 3 | **0** |
| Planted errors caught (of 25) | 19 | **19** |
| False alarms on the 3 correct sentences | 1 | 1 on the iPhone on 11-18; **0** since (iPhone 2026-11-22, twice, the second time on the current build) |
| Median time per sentence, iPhone 17 Pro | 3.3 s | **3.3 s** (the checker takes under a millisecond) |
| Sentences the model answered (of 20) | 19 | **19** (the checker adds no failures) |

- iPhone 17 Pro (iOS 26.7.1), on-device route only, 2026-11-18: `eval/results/2026-11-18-past-mistakes/` (run A, `iphone-killtest-2026-11-19T03-58-33Z.json`) and `eval/results/iphone17pro-2026-11-18-checked/`.
- The same build on the iPhone on 2026-11-22 gave byte-identical answers: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.2 s median (`eval/results/2026-11-22-iphone/`). Display rules added after 11-18 keep that one false alarm off the screen.
- The current build gives the same model answers on the Simulator: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.4 s median (`eval/results/2026-11-22-why-tools-off/killtest-2026-11-22T18-35-10Z.score.txt`). Its newest screen rules change one card: on s15 the screen no longer copies the model's *regardé* → *regarde* after *avons*, and shows only *une* → *un*. On 75 correct everyday sentences they removed all 7 cards the iPhone had shown (`eval/results/2026-11-22-why-tools-off/`). The rules added next (a moved phrase, a possessive across word counts, the article of a day, a gender fact about another noun, and cards that quote only changes the sentence made) leave every model answer and every screen of that kill test unchanged: 19 of 25, 0 wrong facts, 0 false alarms, 3.5 s median, and still no card on the 75 sentences (`eval/results/2026-11-22-guards-cx1/`). The iPhone 17 Pro then ran that build: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.3 s median (`eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.score.txt`). The 75 everyday sentences were not rerun on the phone.
- 1 of the 20 calls failed: s18 (one of the 3 correct sentences) ended in a decoding failure after one retry, so the 0 false alarms shown were counted on the other 2 correct sentences. s18 has no planted error, so the catch count is out of all 25.
- The 3 wrong facts the model stated on its own: *devoirs* and *parents* called feminine, and an agreement fact that gave the infinitive *trouver*. The checker corrected or removed each one.
- What the checker can't do: it rules on facts, not on which words the model changes, so it does not raise the catch count: the 6 planted errors the model misses stay missed.

### Tool calls on the device: measured, then dropped

- With the dictionary checker on, letting the on-device model call the dictionary tools caught no more errors (19 of 25 either way, 0 wrong facts either way) and was slower: 6.6 s against 3.4 s median on an iPhone 17 Pro, with 3 false alarms against 1.
- A tool that gives the model the learner's own past mistakes made it worse: in a test planned in advance (`eval/plans/past-mistakes-2026-11-18.md`) it caught 12 of 25 against 19, with 9 false alarms against 1 (same answers on the Simulator and the iPhone; 4.4 s against 3.3 s median on the phone), because the model copied past mistakes into its answer for the new sentence (`eval/results/2026-11-18-past-mistakes/`).
- So the everyday check runs with no tool calls, followed by the dictionary checker.

### "Why?" without tools: measured, then switched

"Why?" first let the on-device model call the dictionary tools before it explained a change. A test planned in advance (`eval/plans/why-tools-off-2026-11-22.md`, `eval/results/2026-11-22-why-tools-off/`) compared that with the plain model on 44 cards from 59 everyday sentences, same build, iOS Simulator:

| Measure | Plain model, then the dictionary checker (the app now) | Dictionary tools, then the checker |
|---|---|---|
| Wrong grammar facts shown | **0** | 0 |
| Wrong facts the model stated / caught by the dictionary | 14 / 13 | 21 / 11 |
| Cards where the dictionary visibly overruled the model | **4** | 0 |
| Median "Why?" time | **1.9 s** | 5.9–6.6 s |

- With the tools, the model stated no wrong gender or auxiliary at all in these runs; its wrong facts were verb forms filed under the wrong tense or given as the infinitive, which the sheet doesn't show, so most explanations were held back with nothing checked. Without them it sometimes says an être verb takes avoir, and the sheet shows the dictionary's fact on the highlighter: "arriver takes être in the passé composé. Corrected by dictionary. The model said avoir." (*Le bus a arrivé à la gare à huit heures.*)
- The 13 of 14 caught: the one the dictionary didn't rule on was a verb form it couldn't place, and the sheet doesn't show a form the change doesn't write. No wrong fact reached the screen in either setting.
- The iPhone 17 Pro run of 2026-11-19 gave the same two overrides on the shared sentences (1.8 s median without tools, 3.5 s with). The dictionary tools stay in the code behind a Debug flag (`-whyTools on`) for this comparison.

## Run it

**iOS** (Xcode 26.6, an Apple Intelligence iPhone on iOS 26):

1. Create a Firebase project with Firebase AI Logic (Gemini Developer API) and an iOS app with bundle id `com.kaungzinhein.carnet`, then save its `GoogleService-Info.plist` to `ios/Carnet/` (ignored by git).
2. `open ios/Carnet.xcodeproj` (the project is generated from `ios/project.yml` with XcodeGen), pick your team under Signing & Capabilities, and run on the phone.
3. Debug builds use the App Check debug provider: register the token the app prints, or set `AppCheckDebugToken` in the scheme's environment.

4. Turn on **Anonymous** under Authentication, Sign-in method, create the Cloud Firestore database, and deploy the rules: `npx firebase deploy --only firestore:rules --project <your-project>`. Debug builds launched with `-ledgerEmulator` use the Auth and Firestore emulators instead (`npx firebase emulators:start --only auth,firestore`).
5. Optional: publish the Remote Config template, `npx firebase deploy --only remoteconfig --project <your-project>` (`remoteconfig.template.json`: every cloud model name, `gemini-4-hydrogen`'s thinking level, a switch for the Performance traces, a switch for the cloud-check button, and the Challenge order). Every value in it equals the app's built-in default, so the app behaves the same without it.

**Lexicon, eval and rules** (Node 22.18 or later; the rules tests need Java for the Firestore emulator):

```bash
npm install                 # only for the rules tests
npm run test:rules          # Firestore security rules, in the emulator
npm test                    # lexicon and scorer tests
npm run eval:check-gold     # confirm every gold fact against the lexicon
npm run eval:score -- eval/results/simulator-2026-11-16/b-verb-table-tool.json
```

**Chrome extension** (Node 22.18 or later): see [In Chrome](#in-chrome). In `extension/`: `npm test` (the checker's tests, the card and model-state tests, and the comparison with the Swift checker), `npm run typecheck`, `npm run build`, `npm run oracle` (macOS with Xcode: rebuilds the Swift side of the comparison).

**Web**: see `web/README.md`.

## Security

Mapped to Firebase AI Logic's security checklist and production checklist. Only what is done is marked done. No API key, App Check debug token or service-account file is in this repository: `GoogleService-Info.plist` is ignored by git, and the debug token comes from the developer's own scheme environment.

| Checklist item | Status in Carnet |
|---|---|
| App Check token on every Firebase AI Logic request | **Built, not enforced yet.** Every `FirebaseAI` instance is made in `AppCheckConfig`, and a source test checks that no other file makes one. Debug builds use the debug provider with a registered token. Release builds use App Attest with the `production` environment entitlement (the only one App Check accepts), and App Attest is registered for the iOS app in Firebase. The signed Release build carries the entitlement (`eval/results/2026-11-21-app-attest/`). A TestFlight build hasn't called the models yet, so App Attest in Release isn't claimed as working |
| App Check enforced on Firebase AI Logic | **Not yet.** It is a console switch, to be turned on once the TestFlight build's requests show as verified in App Check. Until then the project answers requests that carry no token |
| Limited-use App Check tokens (replay protection) | **Built, off by default.** Every AI request can carry a fresh limited-use token, switched by Remote Config `appcheck_limited_use` (published `false`). Replay protection is not enforced in the console |
| API key restricted to the app | Not yet |
| Sign-in guard before cloud AI calls | **Built.** Every cloud AI call (Challenge review, weekly plan, listening scenes, speech, and the check's cloud route on iPhones without Apple Intelligence) waits for the install's anonymous Firebase account before it starts, joining the sign-in already running rather than starting a second one (`ios/Carnet/Setup/CloudSignIn.swift`, `LedgerAccount.awaitSignedIn`). Firebase AI Logic then adds the account's ID token to the request itself. On-device calls never wait. With no signal the wait ends within 10 s as "offline", so a challenge stays queued, the plan says "No signal" and packs keep what's on the phone. Unit-tested with a fake Firebase Auth, plus a source test that every cloud call goes through it |
| Require signed-in users for AI requests (authenticated-users mode) | Not yet. It's a console switch, and it only makes sense once every installed build has the sign-in guard |
| Firestore locked down | **Done**: rules allow only the signed-in owner to read or write their own notebook, check every field's type, size and allowed values, and deny everything else (27 emulator tests, `npm run test:rules`). Firestore App Check enforcement is not on yet |
| Model names changeable without a new build | **Done** for every cloud model: the weekly plan, the listening scenes, the check's cloud model, the Challenge review (its models, order and thinking level), the fast model behind each fallback and the speech model: Remote Config (`ios/Carnet/Setup/CloudModelConfig.swift`) |
| Monitoring | **Done in code**: a Performance Monitoring trace on every AI call, on-device and cloud (`ios/Carnet/Setup/AITrace.swift`). Firebase AI monitoring (console) for the cloud half is not turned on yet |
| Server prompt templates, template-only mode | Not used. Template-only mode would block the check's cloud model and the speech calls, which have no template |
| Budget alerts and spend caps | Not needed: the project is on the Spark plan with billing off, so nothing can be charged |
| What goes to a model | Your sentences go to Apple's on-device model only (on iPhones with Apple Intelligence), unless that model can't answer one and you tap "Check it in the cloud instead", which sends that one text to Gemini. Only "Plan my week" sends a code-built summary of the notebook to Gemini; a challenge sends the one sentence and change. In Chrome, the extension sends nothing: the sentence, and for the page chat the page text and your messages, go to Chrome's built-in model on the computer. See "What's stored" |

## Why firebase-ios-sdk 12.19.3

Carnet pins firebase-ios-sdk 12.19.3 because it is the last release where Firebase AI Logic itself runs Apple's on-device Foundation Models model and falls back to Gemini in the cloud (`HybridModel`). Version 13 removed that path, and its Foundation Models integration (cloud Gemini only) needs Xcode 27 and iOS 27.

## Data and licences

- App code: Apache-2.0 (`LICENSE`).
- Dictionary data: see `lexicon/LICENSE-DATA`.

## What we'll tell you before you find it

- The listening scenes are written by a model, not recorded by people. They are reviewed in code (quotes, answer keys), not by a teacher.
- Each scene has one speaker. Two-person dialogues aren't voiced yet.
- On the free tier, `gemini-4-hydrogen` rarely answers. It takes 20 requests a day for the whole Firebase project (the limit the server names in its HTTP 429 reply), and it timed out on long answers in our runs. The app still asks it first for plans and scenes and falls back to `gemini-3.5-flash-lite` when it is unavailable, and the screen names the model that answered ("(fallback)", "(backup model)", or the reviewer's name). What it did in our recorded runs: it wrote all four listening packs that ship in the app (2026-11-20, `ios/Carnet/Resources/ListeningSeed/*/manifest.json`) and answered 4 of the 10 challenge reviews of `eval/results/2026-11-20-var-challenge/`; it answered none of the 39 calls after that: 3 weekly plans (`eval/results/2026-11-20-weekly-plan/`), 24 review calls (`eval/results/2026-11-21-var-latency/`) and 12 thinking-level calls (`eval/results/2026-11-21-thinking-level/`). Every plan and every review in those runs came from flash-lite.
- In "Explain this line", only grammar facts are checked. The English notes on meaning come from the on-device model and can be wrong (on the Simulator it called the imperative *arrivez* a question); the pack's own gloss is given to the model to keep it on track.
- On a heard line the on-device model sometimes names a fact the dictionary cannot check (a word it does not hold, such as *accrochage*); those facts are shown as "not in the dictionary", never as checked.

- The speech numbers come from synthetic voices on a Mac, not from learners on an iPhone. The Simulator can't run Apple's speech models, and a real learner's accent and microphone will do worse than a clean synthetic voice.
- A question carried only by the rising tone counts only if the speech model writes a question mark. On short clips `SpeechTranscriber` often doesn't, so the learner may have to add "?".
- Pace and pauses come from the speech model's word timings. When it gives one time for several words, the time is split evenly between them.

- The notebook belongs to an anonymous account per install. There is no sign-in to carry it to a new phone, and deleting the app loses it.
- **Your notebook starts again empty 30 days after Carnet made your anonymous account** (at the first launch with a signal). Firebase's automatic clean-up of anonymous accounts is on for this project, so it deletes the account 30 days after it was made; the app then signs in with a new account and an empty notebook, and the dictionary record starts again with it. The welcome screens' "What's stored" button says so too.
- Firebase's 30-day clean-up deletes the anonymous account, not its Firestore documents. Once the account is gone they can't be read (the rules allow only the owner), but they stay in the database until a clean-up job removes them. Spark has no Cloud Functions, so that job isn't there yet.
- In the weekly plan, the practice sentences are written by the model. They are exercises, not facts: code leaves out a sentence that pairs a noun with an article of the other gender, uses the focus verb with the other auxiliary, or mentions family, illness or death, but it does not check every word of a sentence.
- The on-device model sometimes "fixes" words that were right. The check screen puts your own words back, in code, where a change is no grammar fix: a word the dictionary doesn't know written over one it does, a change of meaning (words dropped or swapped, a negation taken out as in *ne marche plus* → *marche toujours*, an adverb swapped for its opposite, a possessive put for an article as in *un ami* → *mon ami* or *du bureau* → *de mon bureau*, the article of a day or time of day deleted as in *le jeudi* → *jeudi*), a phrase only moved to another place in the sentence (it goes back where you wrote it, and is never written twice; a colour or nationality moved from before its noun to after it stays moved, because that is French word order: *une rouge voiture* → *une voiture rouge*), an accent dropped from a correct past participle (*je suis rentré* → *rentre*), *à vélo* or *à pied* turned into *en*, and an agreement moved away from a form that already agreed (`RewriteGuard` in `ios/Carnet/Check/CheckPresentation.swift`, each rule with tests). A gender fact backs an article change only when it names the noun that article goes with, and an article change whose only fact named another noun is left out. A card quotes the model's listed change only when the corrected sentence made that change in that place; otherwise it shows the change itself. Changes outside these rules still reach the screen: another preposition or determiner swapped with no grammar reason is shown as a fix, an article deleted before an ordinary noun is shown as a fix, and a moved phrase is recognized only when its words come back unchanged.
- In Chrome, the checker still lets some changes to correct words through. The 5 cards on correct sentences in the run above: *une librairie* → *cette librairie*, an added *toujours*, *un thé* → *du thé*, *j'ai rencontré une amie* → *rencontrée* (which is wrong French), and *leur téléphone* → *leurs téléphones*. The iPhone's Swift checker shows the same five cards for these answers, so the gaps are in the checker, not in the port.
- In Chrome, the page chat's replies are the on-device model's own words and can be wrong, about the page or about grammar; only the French you write is checked by the dictionary. "Why?", Challenge, the notebook, listening, speaking practice and the weekly plan are iPhone only.
- Page reading keeps the selection, or the page's main text found by simple rules (article or main area, no menus, link lists or footers) and cut to fit the model. On unusual pages it can miss the text you meant; select it first.
- The rule on a notebook entry is decided in code from the change and the dictionary. A change the dictionary can't explain is filed under "Other fixes" by its words, so two different wordings of the same slip can be two entries.
