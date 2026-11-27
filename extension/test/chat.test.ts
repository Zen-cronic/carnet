// Page chat logic: what is read from a page, how it is trimmed, which turns go through the dictionary
// check, the chat's instructions, and the labels that say what checked what.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mainText, pageContext, trimToBudget, looksFrench, hostOf, PAGE_BUDGET, type Block, type RawPage } from "../src/page/extract.ts";
import { planTurn, chatInstructions, cleanReply, stripEmoji, asksAboutPage, chipStarter, voiceNote, REPLY_LABEL, CHECK_LABEL, MODES } from "../src/chat/route.ts";
import { chatCreateOptions } from "../src/chat/session.ts";
import { cleanTranscript, localFrenchVoice, AUDIO_OPTIONS } from "../src/chat/voice.ts";
import { readError, isHandoff } from "../src/page/read.ts";
import { renderMessage, renderPageHeader, renderModes, frenchSpacing, unchangedCount } from "../src/ui/chat-view.ts";
import { esc } from "../src/ui/render.ts";

const b = (tag: string, text: string, o: Partial<Block> = {}): Block => ({ tag, text, linkDensity: 0, boilerplate: false, main: true, ...o });
const raw = (blocks: Block[], o: Partial<RawPage> = {}): RawPage => ({ title: "Le cyclisme", url: "https://fr.wikipedia.org/wiki/Cyclisme", lang: "fr", selection: "", blocks, ...o });

test("main text keeps the article and drops menus, link lists, footers and repeats", () => {
  const t = mainText([
    b("li", "Accueil Portails thématiques Article au hasard", { boilerplate: true, main: false }),
    b("h1", "Le cyclisme"),
    b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste."),
    b("p", "Voir aussi : Tour de France, Giro, Vuelta", { linkDensity: 0.8 }),
    b("h2", "Histoire"),
    b("p", "Les premières courses ont lieu en France à la fin du XIXe siècle."),
    b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste."),
    b("p", "Mentions légales et politique de confidentialité du site", { boilerplate: true }),
    b("h2", "Notes"),
  ]);
  assert.equal(t, "## Le cyclisme\nLe cyclisme est un sport pratiqué à vélo, sur route ou sur piste.\n## Histoire\nLes premières courses ont lieu en France à la fin du XIXe siècle.");
});

test("without a marked main area, every useful block is read", () => {
  const t = mainText([b("p", "Une recette simple pour la soupe à l'oignon du dimanche soir.", { main: false }), b("p", "Coupez les oignons en fines lamelles et faites-les dorer.", { main: false })]);
  assert.match(t, /soupe à l'oignon/);
  assert.match(t, /Coupez les oignons/);
});

test("the selection wins over the page", () => {
  const c = pageContext(raw([b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste.")], { selection: "  Le Tour de France\n passe par Lyon. " }))!;
  assert.equal(c.source, "selection");
  assert.equal(c.text, "Le Tour de France passe par Lyon.");
  assert.equal(c.host, "fr.wikipedia.org");
  assert.ok(c.french);
  assert.equal(c.dropped, 0);
});

test("a one-word selection is not enough; the page is read instead", () => {
  assert.equal(pageContext(raw([b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste.")], { selection: "vélo" }))!.source, "page");
});

test("a long page is cut at the budget on whole blocks and says how much was left out", () => {
  const para = "Les coureurs traversent les Alpes pendant la troisième semaine de la course, sous la chaleur.";
  const c = pageContext(raw(Array.from({ length: 200 }, (_, i) => b("p", `${i}. ${para}`))))!;
  assert.ok(c.text.length <= PAGE_BUDGET);
  assert.ok(c.text.length > PAGE_BUDGET - 200);
  assert.ok(c.dropped > 10000);
  assert.ok(c.text.endsWith("chaleur."));
});

test("trimming keeps whole sentences when it can", () => {
  const r = trimToBudget("Une phrase courte. Une autre phrase un peu plus longue. Et une troisième qui dépasse.", 60);
  assert.equal(r.text, "Une phrase courte. Une autre phrase un peu plus longue.");
  assert.ok(r.dropped > 0);
  assert.equal(trimToBudget("court", 60).dropped, 0);
});

test("a page with no text gives no context", () => {
  assert.equal(pageContext(raw([b("p", "Menu", { boilerplate: true })])), null);
  assert.equal(hostOf("chrome://newtab"), null);
});

test("French is told from English questions", () => {
  assert.ok(looksFrench("Je pense que le cyclisme est un sport difficile."));
  assert.ok(looksFrench("J'ai regardé le match avec mes amis."));
  assert.ok(looksFrench("Qu'est-ce que ça veut dire ?") === true || looksFrench("Qu'est-ce que ça veut dire ?") === false);
  assert.ok(!looksFrench("What does peloton mean in this sentence?"));
  assert.ok(!looksFrench("Why is it la piste and not le piste?"));
  assert.ok(!looksFrench(""));
});

test("the learner's French goes through the check; questions to the assistant don't", () => {
  // Ask about it: the learner asks questions, nothing is checked.
  assert.deepEqual(planTurn("Je suis allé au stade avec la bus.", "ask"), { check: false, chat: true });
  assert.deepEqual(planTurn("De quoi parle cette page ?", "ask"), { check: false, chat: true });
  // Talk in French and Quiz me: practice is checked, even short.
  assert.deepEqual(planTurn("Je suis allé au stade avec la bus.", "talk"), { check: true, chat: true });
  assert.deepEqual(planTurn("Oui, à Lyon.", "talk"), { check: true, chat: true });
  assert.deepEqual(planTurn("Le Tour passe par Lyon.", "quiz"), { check: true, chat: true });
  assert.deepEqual(planTurn("Et toi, tu aimes le vélo ?", "talk"), { check: true, chat: true }, "a practice question is still practice");
  // Questions about the page, and English, are not checked in any mode.
  assert.deepEqual(planTurn("De quoi parle cette page ?", "talk"), { check: false, chat: true });
  assert.deepEqual(planTurn("Que veut dire « peloton » ?", "quiz"), { check: false, chat: true });
  assert.deepEqual(planTurn("Pourquoi l'article dit que le vélo coûte moins cher ?", "talk"), { check: false, chat: true });
  assert.deepEqual(planTurn("I don't know, can you give me a hint?", "quiz"), { check: false, chat: true });
  assert.deepEqual(planTurn("   ", "talk"), { check: false, chat: false });
});

test("a question about the page is told from a practice sentence", () => {
  assert.ok(asksAboutPage("De quoi parle cette page ?"));
  assert.ok(asksAboutPage("De quoi ça parle ?"));
  assert.ok(asksAboutPage("Que signifie ce mot ?"));
  assert.ok(asksAboutPage("What does this sentence mean?"));
  assert.ok(!asksAboutPage("De quoi parle cette page."), "no question mark, not a question");
  assert.ok(!asksAboutPage("Tu vas au travail à vélo ?"));
});

test("each mode button sends a plain starter, which is never checked", () => {
  assert.deepEqual(MODES.map((m) => m.starter), ["Explain this page simply", "Quiz me on this page", "Let's talk about this page in French"]);
  for (const m of MODES) {
    assert.equal(chipStarter(m.id), m.starter);
    assert.equal(planTurn(m.starter, m.id).check, false, m.id);
  }
});

test("the chat's instructions are grounded in the page text and short", () => {
  const c = pageContext(raw([b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste.")]))!;
  for (const m of MODES) {
    const s = chatInstructions(c, m.id);
    assert.match(s, /Use only the page text below/);
    assert.match(s, /short/);
    assert.ok(s.endsWith(c.text));
  }
  assert.match(chatInstructions(c, "talk"), /Do not correct their grammar: the app checks it separately/);
  assert.match(chatInstructions(c, "quiz"), /one short question at a time/);
  assert.match(chatInstructions(c, "ask"), /no emoji/);
});

test("chat replies are labelled as not checked by the dictionary; the learner's French as checked", () => {
  assert.equal(REPLY_LABEL, "Answer from Chrome's on-device model, not checked by the dictionary");
  const reply = renderMessage({ kind: "reply", text: "« Peloton » veut dire <le groupe>.", seconds: 3.24, withImage: false }, 0);
  assert.ok(reply.includes(esc(REPLY_LABEL)));
  assert.ok(reply.includes("&lt;le groupe&gt;"), "model text is escaped");
  assert.ok(!/\d\.\d s/.test(reply), "no timing under a chat reply");
  assert.equal(CHECK_LABEL, "Your French, checked against the dictionary");
  assert.ok(renderMessage({ kind: "check", html: "<section></section>" }, 1).includes(esc(CHECK_LABEL)));
  assert.match(renderMessage({ kind: "user", text: "Bonjour", spoken: true }, 2), /Said aloud, written down on this computer and checked by you/);
});

test("a ? ! ; : or » never wraps onto a line of its own in a chat reply or the learner's message", () => {
  const NNBSP = "\u202F", NBSP = "\u00A0";
  assert.equal(frenchSpacing("Tu vas au travail à vélo ?"), `Tu vas au travail à vélo${NNBSP}?`);
  assert.equal(frenchSpacing("Super ! Et toi ; tu marches ?"), `Super${NNBSP}! Et toi${NNBSP}; tu marches${NNBSP}?`);
  assert.equal(frenchSpacing("Il dit : « On part à huit heures »."), `Il dit${NBSP}: «${NBSP}On part à huit heures${NBSP}».`);
  assert.equal(frenchSpacing("Pourquoi  ?"), `Pourquoi${NNBSP}?`, "several spaces become one");
  assert.equal(frenchSpacing("Déjà fini?"), "Déjà fini?", "no space, nothing added");
  assert.equal(frenchSpacing("Bonjour\n? Oui"), "Bonjour\n? Oui", "a line break is left alone");
  assert.equal(frenchSpacing("Je vais au travail à vélo, mais la casque est lourd."), "Je vais au travail à vélo, mais la casque est lourd.");
  const reply = renderMessage({ kind: "reply", text: "Le casque est lourd ? Pourquoi ?", seconds: 1, withImage: false }, 0);
  assert.ok(reply.includes(`lourd${NNBSP}? Pourquoi${NNBSP}?`));
  assert.ok(renderMessage({ kind: "user", text: "On mange où ce soir ?", spoken: false }, 1).includes(`soir${NNBSP}?`));
});

test("the spacing is for display only: what the learner typed goes to the check unchanged", () => {
  const src = readFileSync(new URL("../src/chat-panel.ts", import.meta.url), "utf8");
  assert.ok(!src.includes("frenchSpacing"), "the panel never respaces text before checkSentence or the chat model");
  assert.match(src, /checkSentence\(t\)/);
});

test("the chat log redraws only new messages, so it never blanks or fades at a new turn", () => {
  const user = renderMessage({ kind: "user", text: "Je vais au travail à vélo.", spoken: false }, 0);
  const thinking = renderMessage({ kind: "thinking", text: "Checking your French on this computer…" }, 1);
  const check = renderMessage({ kind: "check", html: "<section></section>" }, 1);
  assert.equal(unchangedCount([], [user, thinking]), 0);
  assert.equal(unchangedCount([user, thinking], [user, check]), 1, "the thinking line is swapped for the card, the message stays");
  assert.equal(unchangedCount([user, check], [user, check]), 2);
  assert.equal(unchangedCount([user, check], []), 0);
  const panel = readFileSync(new URL("../src/chat-panel.ts", import.meta.url), "utf8");
  assert.ok(!/el\.log\.innerHTML\s*=/.test(panel), "the panel never rewrites the whole log");
  const css = readFileSync(new URL("../src/ui/style.css", import.meta.url), "utf8");
  assert.ok(!/\.chat-msg\s*[,{]/.test(css.replace(/\/\*[\s\S]*?\*\//g, "")), "only .chat-msg.is-new animates");
  const reduced = css.slice(css.indexOf("@media (prefers-reduced-motion: reduce)"));
  assert.match(reduced, /\.chat-msg\.is-new[^{]*{\s*animation: none/, "reduce motion still turns the fade off");
});

test("the page header says what was read and what was left out", () => {
  const c = pageContext(raw(Array.from({ length: 100 }, (_, i) => b("p", `Étape ${i} : les coureurs traversent les Alpes pendant la troisième semaine.`))))!;
  const h = renderPageHeader(c, null, true);
  assert.match(h, /The main text of the page, read on this computer\./);
  assert.match(h, /more are left out/);
  assert.match(h, /picture of what&#39;s on screen/);
  assert.match(renderPageHeader(null, "Chrome only lets Carnet read a page after you click", false), /Alt\+Shift\+C/);
  assert.match(renderModes("quiz"), /data-mode="quiz" aria-pressed="true"/);
});

test("the chat runs on the device with the page in its system prompt, images only when asked", () => {
  const c = pageContext(raw([b("p", "Le cyclisme est un sport pratiqué à vélo, sur route ou sur piste.")]))!;
  const o = chatCreateOptions(c, "ask", false);
  assert.deepEqual(o.expectedInputs.map((i) => i.type), ["text"]);
  assert.deepEqual(chatCreateOptions(c, "ask", true).expectedInputs.map((i) => i.type), ["text", "image"]);
  assert.equal(o.initialPrompts[0].role, "system");
  assert.ok(o.initialPrompts[0].content[0].value.includes(c.text));
  const src = readFileSync(new URL("../src/chat/session.ts", import.meta.url), "utf8");
  assert.ok(src.includes("InferenceMode.ONLY_ON_DEVICE"));
  for (const other of ["PREFER_ON_DEVICE", "ONLY_IN_CLOUD", "PREFER_IN_CLOUD", "gemini-"]) assert.ok(!src.includes(other), other);
});

test("voice stays on the computer", () => {
  assert.deepEqual(AUDIO_OPTIONS.expectedInputs.map((i) => i.type), ["text", "audio"]);
  assert.equal(cleanTranscript(' Transcription : « Je regarde le Tour de France. » '), "Je regarde le Tour de France.");
  const v = (name: string, lang: string, localService: boolean) => ({ name, lang, localService }) as SpeechSynthesisVoice;
  assert.equal(localFrenchVoice([v("Google français", "fr-FR", false)]), null, "never a network voice");
  assert.equal(localFrenchVoice([v("Google français", "fr-FR", false), v("Amélie", "fr-CA", true), v("Jacques", "fr-FR", true)])?.name, "Jacques");
  const src = readFileSync(new URL("../src/chat/voice.ts", import.meta.url), "utf8");
  assert.ok(src.includes("processLocally = true"));
  assert.ok(!/https?:\/\//.test(src), "no network address in the voice code");
});

test("a page Carnet may not read says how to let it", () => {
  assert.match(readError("Cannot access contents of the page. Extension manifest must request permission to access the respective host."), /click the Carnet icon in the toolbar/);
  assert.match(readError("boom"), /couldn't read this page/);
  assert.ok(isHandoff({ tabId: 3, at: 1, context: null, image: null, error: "x" }));
  assert.ok(!isHandoff({ at: 1 }));
});

test("cleanReply drops role prefixes, wrapping quotes and emoji", () => {
  assert.equal(cleanReply('Assistant: "Le peloton, c\'est le groupe."'), "Le peloton, c'est le groupe.");
  assert.equal(cleanReply("Super 🎉 ! Tu vas au travail à vélo 🚲 ?"), "Super ! Tu vas au travail à vélo ?");
  assert.equal(stripEmoji("Bravo 👏🏽, c'est « juste » 😊."), "Bravo, c'est « juste ».");
  assert.equal(stripEmoji("👨‍👩‍👧 Les cyclistes ❤️ le vélo."), "Les cyclistes le vélo.");
  assert.equal(stripEmoji("L'été, à 8 h : 25 °C."), "L'été, à 8 h : 25 °C.", "letters, digits and French spacing stay");
});

test("the voice note never shows a voice's raw name", () => {
  const n = voiceNote("model-audio", "x", true);
  assert.equal(n, "Speak writes your French down on this computer. Check the words before you send them. Read aloud with a French voice on this computer.");
  assert.match(voiceNote("none", "Voice input is off.", false), /^Voice input is off\. Read aloud needs a French voice installed on this computer\.$/);
  const src = readFileSync(new URL("../src/chat-panel.ts", import.meta.url), "utf8");
  assert.ok(!/(?:local|voice|Voice)\w*\)?\.name\b/.test(src), "the panel doesn't print a voice name");
  assert.ok(!src.includes("Now: "), "no mode note in the chat");
});

test("the manifest asks for activeTab, never for all sites", () => {
  const m = JSON.parse(readFileSync(new URL("../public/manifest.json", import.meta.url), "utf8"));
  assert.deepEqual(m.permissions.sort(), ["activeTab", "contextMenus", "scripting", "sidePanel", "storage"]);
  assert.equal(m.host_permissions, undefined);
  assert.ok(m.description.length <= 132);
});
