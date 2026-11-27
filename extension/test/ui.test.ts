// The extension's own logic: what the result screen says for each gate outcome, how it is rendered, the
// model-availability states, the right-click hand-off, answer decoding, and the measured prompt staying put.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { fact, mistake as mk, present } from "./helpers.ts";
import { resultView, availabilityView, errorMessage, inputProblem, sourceLine, headline, factLabel, MAX_CHARS } from "../src/ui/view.ts";
import { renderResult, renderAvailability, renderRuns, esc } from "../src/ui/render.ts";
import { decode, modelState, type BuiltIn } from "../src/model/check.ts";
import { pendingFrom, hostOf, isPending } from "../src/selection.ts";
import * as prompt from "../src/model/prompt.ts";

test("a dictionary correction shows the fact on the highlighter and says what the model said", () => {
  const p = present("Le bus a arrivé à la gare.", "Le bus est arrivé à la gare.", [
    mk("a arrivé", "auxiliary", [fact("auxiliary", "arriver", "avoir")], "est arrivé", "Arriver takes avoir."),
  ]);
  const v = resultView(p, 2.64);
  assert.equal(v.headline, "1 thing to fix");
  assert.equal(v.source, "Fixed on this computer by Gemini Nano in Chrome, checked against a French dictionary");
  assert.equal(v.cards.length, 1);
  const f = v.cards[0].facts[0];
  assert.equal(f.text, "arriver takes être in the passé composé");
  assert.equal(f.label, "Corrected by dictionary. The model said avoir.");
  assert.equal(f.mark, "highlighter");
  assert.ok(f.corrected);
  assert.equal(v.corrected, "Le bus est arrivé à la gare.");
  assert.equal(v.details[0], "Took 2.6 seconds");
  const html = renderResult(v);
  assert.match(html, /<s class="wrong">a<\/s> <b class="right">est<\/b>/);
  assert.match(html, /class="fact is-corrected"/);
  assert.match(html, /Corrected by dictionary\. The model said avoir\./);
  assert.match(html, /Nothing was sent anywhere\./);
});

test("a confirmed fact says it matches the dictionary, with a tick", () => {
  const p = present("Je pense que tu as pris la bus ce matin.", "Je pense que tu as pris le bus ce matin.", [
    mk("la bus", "gender", [fact("gender", "bus", "masculin")], "le bus", "Bus is masculine."),
  ]);
  const v = resultView(p, 1.9);
  assert.equal(v.cards[0].facts[0].text, "bus is masculine");
  assert.equal(v.cards[0].facts[0].label, "Matches the French dictionary");
  assert.equal(v.cards[0].facts[0].mark, "check");
  assert.equal(v.cards[0].change, null, "one card: the sentence already shows the change");
});

test("a change the dictionary turns down becomes 'Your words were right'", () => {
  const p = present("Après le cours, je range la salle.", "Après le cours, je range le salle.", [
    mk("la salle", "gender", [fact("gender", "salle", "masculin")], "le salle", "Salle is masculine."),
  ]);
  assert.ok(p.isClean);
  const v = resultView(p, 2);
  assert.equal(v.headline, "Nothing to fix");
  assert.equal(v.source, "Checked on this computer by Gemini Nano in Chrome, then against a French dictionary");
  assert.equal(v.upheld.length, 1);
  assert.equal(v.upheld[0].fact, "salle is feminine");
  assert.equal(v.upheld[0].modelSaid, "masculine");
  assert.equal(v.corrected, null);
  assert.match(v.note ?? "", /turned down the model's change/);
  const html = renderResult(v);
  assert.match(html, /<h3>Your words were right<\/h3>/);
  assert.match(html, /The model said masculine\./);
  assert.match(html, /<mark class="kept">la salle<\/mark>/);
});

test("no change: nothing flagged, and the note says what the dictionary can't do", () => {
  const p = present("Je vais au cinéma avec des amis.", "Je vais au cinéma avec des amis.");
  const v = resultView(p, 1.2);
  assert.equal(v.headline, "Nothing flagged");
  assert.equal(v.source, "Checked on this computer by Gemini Nano in Chrome");
  assert.match(v.note ?? "", /The model suggested no fixes/);
  assert.equal(v.cards.length, 0);
});

test("a fix with no fact to check keeps the model's words, marked not checked", () => {
  const p = present("Il est le professeur de maths.", "Il est professeur de maths.", [mk("le", "other", [], "", "No article before a job after être.")]);
  const v = resultView(p, 1);
  assert.equal(sourceLine(p), "Fixed on this computer by Gemini Nano in Chrome");
  assert.match(v.note ?? "", /had nothing to check here/);
  assert.equal(v.cards[0].explanation, "No article before a job after être.");
  assert.match(renderResult(v), /What the model wrote \(not checked\)/);
});

test("headlines count the cards", () => {
  assert.equal(headline({ isClean: false, upheld: [], cards: [{}, {}] as any }), "2 things to fix");
});

test("every dictionary outcome has the iPhone's label", () => {
  assert.equal(factLabel({ text: "x", status: { kind: "fromDictionary" } }), "Looked up in the French dictionary");
  assert.equal(factLabel({ text: "x", status: { kind: "removed" } }), "Removed. The dictionary disagrees and has no single answer.");
  assert.equal(factLabel({ text: "x", status: { kind: "unchecked" } }), "Not checked. This word isn't in the dictionary.");
});

test("the learner's words and the model's words are escaped", () => {
  assert.equal(esc(`<img src=x onerror="a">&'`), "&lt;img src=x onerror=&quot;a&quot;&gt;&amp;&#39;");
  const html = renderRuns([{ kind: "text", text: "<script>x</script>" }, { kind: "change", wrong: "<b>", right: "</s>" }]);
  assert.ok(!html.includes("<script>"));
  assert.ok(html.includes("&lt;script&gt;"));
  assert.ok(html.includes("&lt;/s&gt;"));
});

test("availability: ready needs no panel; each other state says nothing is sent", () => {
  assert.equal(availabilityView("available"), null);
  for (const s of ["downloadable", "downloading", "unavailable", "no-api"] as const) {
    const v = availabilityView(s)!;
    assert.ok(v.body.includes("Nothing you type is sent anywhere"), s);
    assert.ok(v.body.includes("no cloud fallback"), s);
  }
  assert.equal(availabilityView("downloadable")!.action, "Download the model");
  assert.equal(availabilityView("downloading", 0.424)!.title, "Chrome is downloading its built-in model, 42%");
  assert.equal(availabilityView("downloading", 1.7)!.progress, 100);
  assert.equal(availabilityView("downloading")!.title, "Chrome is downloading its built-in model");
  assert.match(availabilityView("unavailable")!.body, /supported desktop/);
  const html = renderAvailability(availabilityView("downloading", 0.5)!);
  assert.match(html, /role="progressbar"[^>]*aria-valuenow="50"/);
  assert.match(renderAvailability(availabilityView("downloadable")!), /data-action="download"/);
});

const fakeLm = (primary: string, fallback: string): BuiltIn => ({
  availability: async (o: any) => (o.expectedOutputs[0].languages.length === 2 ? primary : fallback),
  create: async () => ({ destroy() {} }),
});

test("model state reads French and English first, then French only", async () => {
  assert.equal(await modelState(undefined), "no-api");
  assert.equal(await modelState(fakeLm("available", "unavailable")), "available");
  assert.equal(await modelState(fakeLm("unavailable", "available")), "available");
  assert.equal(await modelState(fakeLm("downloadable", "downloadable")), "downloadable");
  assert.equal(await modelState(fakeLm("downloading", "downloadable")), "downloading");
  assert.equal(await modelState(fakeLm("unavailable", "unavailable")), "unavailable");
});

test("an answer must have the CheckResult shape", () => {
  assert.ok(decode(`{"corrected":"x","mistakes":[]}`).ok);
  assert.ok(decode(`{"corrected":"x","mistakes":[{"span":"a","type":"gender","correction":"b","explanation":"","facts":[{"kind":"gender","word":"bus","value":"masculin","tense":"","person":0}]}]}`).ok);
  assert.ok(!decode(`{"corrected":"x"`).ok);
  assert.ok(!decode(`{"corrected":"x","mistakes":[{"span":"a"}]}`).ok);
  assert.ok(!decode(`{"corrected":"x","mistakes":[{"span":"a","type":"g","correction":"b","explanation":"","facts":[{"kind":"gender"}]}]}`).ok);
});

test("errors are said in plain words", () => {
  assert.match(errorMessage("decodingFailure"), /came back incomplete, twice/);
  assert.match(errorMessage("QuotaExceededError: The input is too large."), /too long for the on-device model/);
  assert.match(errorMessage("AIError: Inference mode is ONLY_ON_DEVICE, but an on-device model is not available."), /isn't ready on this computer/);
  assert.equal(errorMessage("TypeError: x"), "Something went wrong during the check. Try again.");
});

test("input: empty or too long is refused before the model runs", () => {
  assert.ok(inputProblem("   "));
  assert.equal(inputProblem("Je suis allé au marché."), null);
  assert.match(inputProblem("a".repeat(MAX_CHARS + 1)) ?? "", /up to 600 characters/);
});

test("a right-click hands over the selected text and the page's host", () => {
  const p = pendingFrom("  J'ai  acheté\n une billet. ", "https://www.example.com/a?b", 5)!;
  assert.deepEqual(p, { text: "J'ai acheté une billet.", from: "www.example.com", at: 5 });
  assert.equal(pendingFrom("   ", "https://x.y"), null);
  assert.equal(hostOf("chrome://extensions"), null);
  assert.equal(hostOf(undefined), null);
  assert.ok(isPending(p));
  assert.ok(!isPending({ text: 1 }));
});

const sha = (x: unknown) => createHash("sha256").update(JSON.stringify(x)).digest("hex");

test("the prompt and model settings are the ones the held-out numbers were measured with", () => {
  assert.equal(sha(prompt.INSTRUCTIONS), "bfabe5d385d4d2dd6cec56fce2b33cfccf72dff5c1b9f112f82fd59195b17762");
  assert.equal(sha(prompt.CHECK_RESULT_SCHEMA), "66b60a260e238da6511dba309551a851904bc23ff76c0ef4250d4ef384edf87a");
  assert.equal(sha(prompt.LANGUAGES), "ba746dfa90b4f3ba899e987be8a46962e1c0ecf5834d2420d86a0793857e9cf2");
  assert.equal(sha(prompt.LANGUAGES_FALLBACK), "00f21d5c2b8366039ba825a97f2cc3bcebf34a8d3a1638410f6aec8183053b04");
  assert.equal(sha(prompt.GREEDY), "a83c78eb23fbcb22c1547365a3f0e6f80337afddff9114e0b20ace44e0dfbbca");
  assert.equal(prompt.userPrompt("x"), "Phrase : x");
});

test("the instructions are the iPhone's, word for word", () => {
  const swift = readFileSync(new URL("../../ios/Carnet/AI/SentenceChecker.swift", import.meta.url), "utf8");
  const block = /static let instructionsWithoutTools = """\n([\s\S]*?)\n\s*"""/.exec(swift)?.[1];
  assert.ok(block, "SentenceChecker.instructionsWithoutTools");
  // Swift's multi-line string: indentation removed, a trailing backslash joins the next line.
  const joined = block.split("\n").map((l) => l.trim()).join("\n").replace(/\\\n/g, "");
  assert.equal(prompt.INSTRUCTIONS, joined);
});

test("the check runs on the device only and never names a cloud model", () => {
  const src = readFileSync(new URL("../src/model/check.ts", import.meta.url), "utf8");
  assert.ok(src.includes("InferenceMode.ONLY_ON_DEVICE"));
  for (const other of ["PREFER_ON_DEVICE", "ONLY_IN_CLOUD", "PREFER_IN_CLOUD", "gemini-"]) assert.ok(!src.includes(other), other);
  const fb = readFileSync(new URL("../src/firebase.ts", import.meta.url), "utf8");
  assert.ok(!/import .*app-check/.test(fb), "no App Check in the extension");
});
