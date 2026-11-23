# Design polish: before and after

Real Simulator captures (iPhone 17 Pro, iOS 26.5, Apple's on-device model through the host), status bar set to 9:41 with a full battery. Each file is `<state>-<mode>.png`: `light`, `dark`, or `xxl` (light mode at the accessibility text size Extra Extra Large). `before/` is the app before the polish pass, `after/` is the branch after it.

| State | How it was opened (Debug launch flags) |
|---|---|
| write-empty, write-idle | the Write tab, empty and with the example sentence typed |
| write-result | a live on-device check of "Je pense que tu as pris la bus ce matin." |
| write-corrected | `-simulateDictionaryCorrection`: a fixed model answer through the real dictionary check |
| write-trust, write-trust-mixed | `-simulateTurnedDown`: the "Your words were right" card, alone and next to a real fix |
| write-failed, write-unavailable | `-simulateCheckFailure`, `-simulateModelUnavailable` |
| why-sheet | Why? on the corrected card, explained on the phone |
| challenge-waiting | Challenge with `-simulateOffline` |
| challenge-overturned, challenge-upheld | Challenge on the test cases w2 and r1, reviewed live in the cloud (after only) |
| speak, speak-result | the Speak tab, and a typed role-play checked on the phone |
| listen, listen-pack, listen-scene, listen-graded, listen-explain | the Listen tab with the bundled packs |
| mistakes, mistakes-footer, mistakes-unfinished | My mistakes with `-seedLedger`; the last one adds `-seedUnfinished` (after only) |
| plan | the weekly plan before a plan is made |
| record, record-footer | the dictionary record with `-seedRecord` |
| onboarding, try-it | the first-run screens (after only) |
