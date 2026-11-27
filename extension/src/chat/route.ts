// Page chat, decided in code: which of the learner's turns go through the dictionary check, the chat's
// instructions, and the labels on every reply. The model only talks; the check and its gate stay the
// one place where grammar facts are confirmed.
import { looksEnglish, looksFrench, type PageContext } from "../page/extract.ts";

export type ChatMode = "ask" | "quiz" | "talk";

export const MODES: { id: ChatMode; label: string; starter: string }[] = [
  { id: "ask", label: "Ask about it", starter: "" },
  { id: "quiz", label: "Quiz me", starter: "Quiz me on this page: one short question in French." },
  { id: "talk", label: "Talk in French", starter: "Ask me one simple question in French about this page." },
];

/** Under every model reply: what wrote it, and that the dictionary didn't check it. */
export const REPLY_LABEL = "Answer from Chrome's on-device model, not checked by the dictionary";
/** Over the cards for the learner's own French in the chat. */
export const CHECK_LABEL = "Your French, checked like a sentence: the model's fixes, then the dictionary";

export interface TurnPlan {
  /** Run the sentence check and its dictionary gate on the learner's text first. */
  check: boolean;
  /** Send the turn to the chat model. */
  chat: boolean;
}

/** Any French the learner writes or says goes through the sentence check. In "Talk in French" every
 * turn is practice, so it is checked even when it is short. Questions in English are not checked. */
export function planTurn(text: string, mode: ChatMode): TurnPlan {
  const t = text.trim();
  if (!t) return { check: false, chat: false };
  const words = t.split(/\s+/).length;
  const french = looksFrench(t);
  // In "Talk in French" and "Quiz me" a reply is practice: checked unless it is plainly English.
  const practice = mode === "talk" || mode === "quiz";
  const check = practice ? !looksEnglish(t) && (french || words <= 6) : french && words >= 3;
  return { check, chat: true };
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
    "",
    "PAGE TEXT:",
    page.text,
  ].join("\n");
}

/** Chrome's model sometimes wraps a reply in quotes or adds role prefixes; the screen shows plain text. */
export function cleanReply(text: string): string {
  return text.replace(/^\s*(?:assistant|carnet)\s*:\s*/i, "").replace(/^"([\s\S]*)"$/, "$1").trim();
}

/** Turns kept in the chat's history: the page text is resent with each turn, so older turns go first. */
export const HISTORY_TURNS = 6;
