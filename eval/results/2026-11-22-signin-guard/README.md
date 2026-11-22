# Sign-in guard smoke test, 2026-11-22

**Question:** on a fresh install, does the first cloud AI call wait for the anonymous Firebase sign-in, then succeed?

**Setup:** Debug build of this branch on a newly erased iOS 26.5 Simulator (iPhone 17 Pro), App Check debug provider, project `build-hybrid-ai-2026`. Launch flags:

```
-challengeFixture w2 -autoChallenge 0 -challengeShot YES -reviewModel gemini-3.5-flash-lite -signInDelay 4
```

- `-challengeFixture w2` puts challenge case w2 (`eval/challenge/cases.json`) on the check screen. `-autoChallenge 0` challenges it about 1 s later, so the Challenge review is the install's first cloud call.
- `-signInDelay 4` holds the first anonymous sign-in back for 4 s, so the review starts while the sign-in is still running. On a fast network the sign-in would otherwise finish before the tap.
- `-reviewModel gemini-3.5-flash-lite` keeps the review on flash-lite only (no gemini-4-hydrogen second opinion). Both flags are Debug-only.

**Result: pass.**

- `console.txt`: the review waited 3,989 ms for the sign-in and went ahead signed in. Only one sign-in ran.
- `challenge-w2-after-wait.png`: "Correction overturned", reviewed in the cloud by gemini-3.5-flash-lite and checked against the dictionary. It took 5.3 s in all, including the wait. This matches w2's expected outcome.

**Not shown here:** authenticated-users mode is still off in the console, so this run shows the wait and the signed-in request, not a 401 being avoided. Firebase AI Logic adds the ID token itself when a user is signed in (firebase-ios-sdk 12.19.3, `FirebaseAI/Sources/Extensions/Internal/FirebaseInfo+Headers.swift`, `Authorization: Firebase <token>`).
