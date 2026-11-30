# Carnet: technical notes

The detail behind the [README](../README.md): how each feature works, the tests behind each choice, and the full list of known limits. Every number, its data and how to recompute it: [FACTS.md](../FACTS.md).

## Why the everyday check calls the on-device model directly

Why the everyday check doesn't use the `HybridModel` when Apple Intelligence is on: in firebase-ios-sdk 12.19.3 a `HybridModel` falls back to the cloud on any on-device error, so a learner's sentence could leave the phone without them knowing, and the app's own retry (one seeded retry after a decoding failure) would be replaced by a cloud call. Choosing the on-device model directly keeps the sentence on the phone and keeps the README's measured accuracy unchanged.

## Where every answer says it ran

Every answer says in plain words where it ran and which model produced it ("Fixed on this iPhone by Apple's on-device model, checked against a French dictionary", "Written by gemini-4-hydrogen, voiced by gemini-3.8-flash-tts" on the shipped listening packs, "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary", and "Planned in the cloud by gemini-3.5-flash-lite (fallback) after reading 25 mistakes from 30 days" when hydrogen was unavailable).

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

- **Seen before.** When a new card is about a word and rule already in the notebook, the card says so: "You wrote this last week too", or "You've written this 3 times this month". Code reads the notebook and writes that line. The everyday check, "Why?", the challenge review and the listening pack never put the notebook into a prompt: in the past-mistakes test ("Tool calls on the device" below), the on-device model copied history into its answers, so history stays in code there (a unit test checks those prompts and the model-calling files). The one exception is the weekly plan below, and only when you ask for it.
- **My mistakes.** A list reachable from the Write tab, grouped by rule (noun gender, être or avoir, verb forms, agreement, other), most frequent first.
- **Dictionary record.** A card at the top of My mistakes counts what the check screen showed on this iPhone: checks run, how many ran on the phone, grammar facts the dictionary confirmed, facts the model got wrong that the dictionary fixed, and changes turned down so your words stayed, with the last 5 of each kind. Code counts them; no model writes these numbers. The counts are kept in a file on the phone and never sent; the challenge counts are read from the notebook in Firestore. Below them it shows the measured results from the README's proof table, read from files shipped inside the app. Screens: `docs/screens/record/`.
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
- **Anonymous accounts are deleted 30 days after they were created** (Firebase's automatic clean-up is on). After that nobody can read that account's mistake log: the security rules only let the account itself read it, and the app starts a new, empty notebook under a new account. The documents themselves are not removed by the clean-up; see "What we'll tell you" in the README.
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

## Accuracy test: run history

- iPhone 17 Pro (iOS 26.7.1), on-device route only, 2026-11-18: `eval/results/2026-11-18-past-mistakes/` (run A, `iphone-killtest-2026-11-19T03-58-33Z.json`) and `eval/results/iphone17pro-2026-11-18-checked/`.
- The same build on the iPhone on 2026-11-22 gave byte-identical answers: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.2 s median (`eval/results/2026-11-22-iphone/`). Display rules added after 11-18 keep that one false alarm off the screen.
- The current build gives the same model answers on the Simulator: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.4 s median (`eval/results/2026-11-22-why-tools-off/killtest-2026-11-22T18-35-10Z.score.txt`). Its newest screen rules change one card: on s15 the screen no longer copies the model's *regardé* → *regarde* after *avons*, and shows only *une* → *un*. On 75 correct everyday sentences they removed all 7 cards the iPhone had shown (`eval/results/2026-11-22-why-tools-off/`). The rules added next (a moved phrase, a possessive across word counts, the article of a day, a gender fact about another noun, and cards that quote only changes the sentence made) leave every model answer and every screen of that kill test unchanged: 19 of 25, 0 wrong facts, 0 false alarms, 3.5 s median, and still no card on the 75 sentences (`eval/results/2026-11-22-guards-cx1/`). The iPhone 17 Pro then ran that build: 19 of 25 caught, 0 wrong facts and 0 false alarms shown, 3.3 s median (`eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.score.txt`). The 75 everyday sentences were not rerun on the phone.
- 1 of the 20 calls failed: s18 (one of the 3 correct sentences) ended in a decoding failure after one retry, so the 0 false alarms shown were counted on the other 2 correct sentences. s18 has no planted error, so the catch count is out of all 25.
- The 3 wrong facts the model stated on its own: *devoirs* and *parents* called feminine, and an agreement fact that gave the infinitive *trouver*. The checker corrected or removed each one.
- What the checker can't do: it rules on facts, not on which words the model changes, so it does not raise the catch count: the 6 planted errors the model misses stay missed.

## Tool calls on the device: measured, then dropped

- With the dictionary checker on, letting the on-device model call the dictionary tools caught no more errors (19 of 25 either way, 0 wrong facts either way) and was slower: 6.6 s against 3.4 s median on an iPhone 17 Pro, with 3 false alarms against 1.
- A tool that gives the model the learner's own past mistakes made it worse: in a test planned in advance (`eval/plans/past-mistakes-2026-11-18.md`) it caught 12 of 25 against 19, with 9 false alarms against 1 (same answers on the Simulator and the iPhone; 4.4 s against 3.3 s median on the phone), because the model copied past mistakes into its answer for the new sentence (`eval/results/2026-11-18-past-mistakes/`).
- So the everyday check runs with no tool calls, followed by the dictionary checker.

## "Why?" without tools: measured, then switched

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

## Why firebase-ios-sdk 12.19.3

Carnet pins firebase-ios-sdk 12.19.3 because it is the last release where Firebase AI Logic itself runs Apple's on-device Foundation Models model and falls back to Gemini in the cloud (`HybridModel`). Version 13 removed that path, and its Foundation Models integration (cloud Gemini only) needs Xcode 27 and iOS 27.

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

## More limits

- In "Explain this line", only grammar facts are checked. The English notes on meaning come from the on-device model and can be wrong (on the Simulator it called the imperative *arrivez* a question); the pack's own gloss is given to the model to keep it on track.
- On a heard line the on-device model sometimes names a fact the dictionary cannot check (a word it does not hold, such as *accrochage*); those facts are shown as "not in the dictionary", never as checked.
- The speech numbers come from synthetic voices on a Mac, not from learners on an iPhone. The Simulator can't run Apple's speech models, and a real learner's accent and microphone will do worse than a clean synthetic voice.
- A question carried only by the rising tone counts only if the speech model writes a question mark. On short clips `SpeechTranscriber` often doesn't, so the learner may have to add "?".
- Pace and pauses come from the speech model's word timings. When it gives one time for several words, the time is split evenly between them.
- Firebase's 30-day clean-up deletes the anonymous account, not its Firestore documents. Once the account is gone they can't be read (the rules allow only the owner), but they stay in the database until a clean-up job removes them. Spark has no Cloud Functions, so that job isn't there yet.
- In the weekly plan, the practice sentences are written by the model. They are exercises, not facts: code leaves out a sentence that pairs a noun with an article of the other gender, uses the focus verb with the other auxiliary, or mentions family, illness or death, but it does not check every word of a sentence.
- The on-device model sometimes "fixes" words that were right. The check screen puts your own words back, in code, where a change is no grammar fix: a word the dictionary doesn't know written over one it does, a change of meaning (words dropped or swapped, a negation taken out as in *ne marche plus* → *marche toujours*, an adverb swapped for its opposite, a possessive put for an article as in *un ami* → *mon ami* or *du bureau* → *de mon bureau*, the article of a day or time of day deleted as in *le jeudi* → *jeudi*), a phrase only moved to another place in the sentence (it goes back where you wrote it, and is never written twice; a colour or nationality moved from before its noun to after it stays moved, because that is French word order: *une rouge voiture* → *une voiture rouge*), an accent dropped from a correct past participle (*je suis rentré* → *rentre*), *à vélo* or *à pied* turned into *en*, and an agreement moved away from a form that already agreed (`RewriteGuard` in `ios/Carnet/Check/CheckPresentation.swift`, each rule with tests). A gender fact backs an article change only when it names the noun that article goes with, and an article change whose only fact named another noun is left out. A card quotes the model's listed change only when the corrected sentence made that change in that place; otherwise it shows the change itself. Changes outside these rules still reach the screen: another preposition or determiner swapped with no grammar reason is shown as a fix, an article deleted before an ordinary noun is shown as a fix, and a moved phrase is recognized only when its words come back unchanged.
- Page reading keeps the selection, or the page's main text found by simple rules (article or main area, no menus, link lists or footers) and cut to fit the model. On unusual pages it can miss the text you meant; select it first.
- The rule on a notebook entry is decided in code from the change and the dictionary. A change the dictionary can't explain is filed under "Other fixes" by its words, so two different wordings of the same slip can be two entries.
