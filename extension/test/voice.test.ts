// Voice input: which route this Chrome gets (on-device speech recognition first, its download second, the
// built-in model's audio input last), how Chrome's results become the message box's text, and the
// silence guard in front of the model.
import { test, afterEach } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { voiceRoute, getFrenchSpeech, joinResults, endSentence, peakLevel, transcribeWithModel, SILENCE, SPEECH_PACK, AGREE } from "../src/chat/voice.ts";
import { agreement } from "../src/chat/words.ts";
import { voiceNote } from "../src/chat/route.ts";
import { micLabel } from "../src/ui/chat-view.ts";

const g = globalThis as any;
afterEach(() => { delete g.SpeechRecognition; delete g.webkitSpeechRecognition; delete g.LanguageModel; });

function fakeRecognition(state: string, installs = true) {
  const calls: unknown[] = [];
  const SR: any = function () {};
  SR.available = async (o: unknown) => { calls.push(["available", o]); return state; };
  SR.install = async (o: unknown) => { calls.push(["install", o]); if (installs) state = "available"; return installs; };
  return { SR, calls };
}
const fakeModel = (state: string) => ({ availability: async () => state, create: async () => { throw new Error("the model must not be called"); } });

test("on-device speech recognition comes first, asked for French on this computer only", async () => {
  const { SR, calls } = fakeRecognition("available");
  g.SpeechRecognition = SR;
  g.LanguageModel = fakeModel("available");
  assert.equal((await voiceRoute()).route, "local-recognition");
  assert.deepEqual(calls[0], ["available", { langs: ["fr-FR"], processLocally: true }]);
  assert.equal(SPEECH_PACK.processLocally, true);
});

test("when Chrome's French speech is a download, Speak offers the download, even if the model takes audio", async () => {
  g.SpeechRecognition = fakeRecognition("downloadable").SR;
  g.LanguageModel = fakeModel("available");
  assert.equal((await voiceRoute()).route, "get-recognition");
  g.SpeechRecognition = fakeRecognition("downloading").SR;
  assert.equal((await voiceRoute()).route, "get-recognition");
});

test("the download is asked for once and counts only when Chrome then reports French as available", async () => {
  const ok = fakeRecognition("downloadable");
  g.SpeechRecognition = ok.SR;
  assert.equal(await getFrenchSpeech(), true);
  assert.deepEqual(ok.calls.map((c) => (c as unknown[])[0]), ["install", "available"]);
  g.SpeechRecognition = fakeRecognition("downloadable", false).SR;
  assert.equal(await getFrenchSpeech(), false);
});

test("without on-device recognition the model's audio input is the fallback, and with neither voice is off", async () => {
  g.SpeechRecognition = fakeRecognition("unavailable").SR;
  g.LanguageModel = fakeModel("available");
  assert.equal((await voiceRoute()).route, "model-audio");
  g.LanguageModel = fakeModel("unavailable");
  const off = await voiceRoute();
  assert.equal(off.route, "none");
  assert.match(off.detail, /Nothing is sent to a cloud speech service/);
  delete g.SpeechRecognition;
  delete g.LanguageModel;
  assert.equal((await voiceRoute()).route, "none");
});

test("Chrome's results become one line: settled words, then words still changing, capitalised", () => {
  const r = (t: string) => [{ transcript: t }];
  assert.equal(joinResults([]), "");
  assert.equal(joinResults([r("je vais au cinéma")]), "Je vais au cinéma");
  assert.equal(joinResults([r("s'il vous plaît"), r(" après le match")]), "S'il vous plaît après le match");
  assert.equal(joinResults([r("  écoute  "), r("")]), "Écoute");
});

test("a transcript ends as a sentence unless it already does", () => {
  assert.equal(endSentence("Je vais au cinéma"), "Je vais au cinéma.");
  assert.equal(endSentence("Tu viens ?"), "Tu viens ?");
  assert.equal(endSentence(""), "");
});

test("a silent recording never reaches the model, which would invent French from it", async () => {
  assert.equal(peakLevel([0, -0.004, 0.003]), 0.004);
  assert.equal(peakLevel(new Float32Array([0.2, -0.5])), 0.5);
  g.LanguageModel = fakeModel("available");
  assert.deepEqual(await transcribeWithModel({ blob: new Blob([]), peak: SILENCE / 2 }), { text: "", unclear: false });
});

test("Speak's labels and note for the download step", () => {
  assert.equal(micLabel("get"), "Download French speech");
  assert.equal(micLabel("getting"), "Downloading…");
  assert.equal(micLabel("idle"), "Speak");
  const n = voiceNote("get-recognition", "x", true);
  assert.match(n, /downloads its French speech recognition once from Google/);
  assert.match(n, /on this computer/);
  assert.equal(voiceNote("local-recognition", "x", false), "Speak writes your French down on this computer. Check the words before you send them. Read aloud needs a French voice installed on this computer.");
});

test("the panel never sends while Speak is listening, and shows the words in a read-only box", () => {
  const src = readFileSync(new URL("../src/chat-panel.ts", import.meta.url), "utf8");
  assert.match(src, /if \(micState === "recording"\) return;/);
  assert.match(src, /el\.input\.readOnly = micState === "recording"/);
});

test("two model transcripts that disagree mark the transcript unclear", () => {
  assert.equal(AGREE, 0.8);
  assert.ok(agreement("On se retrouve devant le café à 8h ?", "On se retrouve devant le café à huit heures.") >= AGREE);
  assert.ok(agreement("Je cherche un pull bleu en taille moyenne.", "Je cherche une blonde taïwanaise.") < AGREE);
  const src = readFileSync(new URL("../src/chat-panel.ts", import.meta.url), "utf8");
  assert.match(src, /didn't catch that clearly\. Check the words/);
});
