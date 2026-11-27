// One sentence checker and one dictionary per page, shared by the sentence check and the page chat, so a
// sentence written in the chat is checked exactly like one typed in the Check box.
import { ai } from "../firebase.ts";
import { createChecker, type Checker } from "./check.ts";
import { Lexicon, type LexiconFile } from "../gate/lexicon.ts";
import { runGate } from "../gate/gate.ts";
import type { CheckPresentation } from "../gate/check-presentation.ts";
import lexiconUrl from "../../../lexicon/data/lexicon-fr.json?url";

let lexicon: Promise<Lexicon> | null = null;
export const loadLexicon = () => (lexicon ??= fetch(lexiconUrl).then((r) => r.json() as Promise<LexiconFile>).then((f) => new Lexicon(f)));

let checker: Promise<Checker> | null = null;
export function getChecker(onProgress?: (p: number) => void): Promise<Checker> {
  checker ??= createChecker(ai, onProgress);
  checker.catch(() => { checker = null; });
  return checker;
}
export function resetChecker() { checker = null; }

export type SentenceCheck =
  | { ok: true; presentation: CheckPresentation; ms: number; retried: boolean }
  | { ok: false; error: string };

/** The sentence check as the Check box runs it: the model on the device, then the dictionary gate. */
export async function checkSentence(sentence: string): Promise<SentenceCheck> {
  const [c, lex] = await Promise.all([getChecker(), loadLexicon()]);
  const attempt = await c.check(sentence);
  if (!attempt.ok) return { ok: false, error: attempt.error };
  if (attempt.inferenceSource !== "on_device") return { ok: false, error: "not available" };
  const { presentation } = runGate(sentence, attempt.raw, lex);
  return { ok: true, presentation, ms: attempt.ms, retried: attempt.retried };
}
