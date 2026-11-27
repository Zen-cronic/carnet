// Page chat, decided in code: which of the learner's turns go through the dictionary check, the chat's
// instructions, and the labels on every reply. The model only talks; the check and its gate stay the
// one place where grammar facts are confirmed.
import { looksEnglish, looksFrench, type PageContext } from "../page/extract.ts";

export type ChatMode = "ask" | "quiz" | "talk";

/** Each mode's button. Tapped with an empty message box, it sends its starter straight away, like a
 * suggestion chip. */
export const MODES: { id: ChatMode; label: string; starter: string }[] = [
  { id: "ask", label: "Ask about it", starter: "Explain this page simply" },
  { id: "quiz", label: "Quiz me", starter: "Quiz me on this page" },
  { id: "talk", label: "Talk in French", starter: "Let's talk about this page in French" },
];

/** Under every model reply: what wrote it, and that the dictionary didn't check it. */
export const REPLY_LABEL = "Answer from Chrome's on-device model, not checked by the dictionary";
/** Over the cards for the learner's own French in the chat. */
export const CHECK_LABEL = "Your French, checked against the dictionary";

export interface TurnPlan {
  /** Run the sentence check and its dictionary gate on the learner's text first. */
  check: boolean;
  /** Send the turn to the chat model. */
  chat: boolean;
}

const ABOUT_PAGE = /\b(page|article|texte|text|site|passage|paragraphe|paragraph|phrase|sentence|mot|mots|word|words|expression|veut dire|signifie|mean|means|traduire|translate|résume|résumer|summari[sz]e|explique|expliquer|explain)\b/i;
const WHAT_ABOUT = /^de quoi (?:ça|cela|il|elle|on) parle\b/i;

/** A question to the assistant about the page ("De quoi parle cette page ?", "Que veut dire peloton ?"),
 * not French the learner is practising. */
export function asksAboutPage(text: string): boolean {
  const t = text.trim();
  if (!t.endsWith("?")) return false;
  return ABOUT_PAGE.test(t) || WHAT_ABOUT.test(t);
}

/** Which turns go through the sentence check. In "Ask about it" the learner asks questions, so nothing is
 * checked. In "Talk in French" and "Quiz me" a turn is practice and is checked, even when short, unless it is
 * plainly English or a question to the assistant about the page. */
export function planTurn(text: string, mode: ChatMode): TurnPlan {
  const t = text.trim();
  if (!t) return { check: false, chat: false };
  if (mode === "ask" || asksAboutPage(t) || looksEnglish(t)) return { check: false, chat: true };
  const words = t.split(/\s+/).length;
  return { check: looksFrench(t) || words <= 6, chat: true };
}

/** The chat's system prompt: short, level-appropriate replies grounded in the page text. */
export function chatInstructions(page: PageContext, mode: ChatMode): string {
  const where = page.source === "selection" ? "the part of a web page the learner selected" : `the web page "${page.title}"`;
  const job = {
    ask: "The learner asks about the page's French: what a sentence or a word means, or why a form is used. Answer in English in at most three short sentences, quoting the French words you explain.",
    quiz: "Quiz the learner on the page. Ask one short question at a time, in simple French, about something the page says. When they answer, say in one English sentence whether the answer fits the page, then ask the next question.",
    talk: "Practise speaking about the page with the learner, in simple French (level A2 to B1). Reply in one or two short French sentences and end with one question about the page. Do not correct their grammar: the app checks it separately.",
  }[mode];
  return [
    `You are Carnet, a friendly French tutor. You help a learner preparing for a French exam read ${where}.`,
    job,
    "Use only the page text below. If the page doesn't say, say so. Keep every reply short.",
    "Write plain text: no emoji, no lists, no headings.",
    "",
    "PAGE TEXT:",
    page.text,
  ].join("\n");
}

/** Chrome's model sometimes wraps a reply in quotes, adds role prefixes or emoji; the screen shows plain text. */
export function cleanReply(text: string): string {
  return stripEmoji(text).replace(/^\s*(?:assistant|carnet)\s*:\s*/i, "").replace(/^"([\s\S]*)"$/, "$1").trim();
}

/** Emoji (and their joiners and variation selectors) out; letters, accents, « » and punctuation stay. */
export function stripEmoji(text: string): string {
  return text
    .replace(/[\p{Extended_Pictographic}\p{Emoji_Modifier}\u{1F1E6}-\u{1F1FF}\u200D\uFE0E\uFE0F\u20E3]/gu, "")
    .replace(/[ \t]{2,}/g, " ")
    .replace(/ +([.!?,;:])/g, (m, p) => (p === ":" || p === ";" || p === "!" || p === "?" ? m : p))
    .trim();
}

/** Turns kept in the chat's history: the page text is resent with each turn, so older turns go first. */
export const HISTORY_TURNS = 6;

export function chipStarter(mode: ChatMode): string {
  return MODES.find((m) => m.id === mode)!.starter;
}

/** The line under the message box about voice: what it uses, in plain words, never a voice's raw name. */
export function voiceNote(route: "local-recognition" | "get-recognition" | "model-audio" | "none", detail: string, localVoice: boolean): string {
  const input = route === "none" ? detail
    : route === "get-recognition" ? "To speak, Chrome first downloads its French speech recognition once from Google (about 230 MB). Then your voice is turned into text on this computer."
    : "Speak writes your French down on this computer. Check the words before you send them.";
  const output = localVoice ? " Read aloud with a French voice on this computer." : " Read aloud needs a French voice installed on this computer.";
  return input + output;
}
