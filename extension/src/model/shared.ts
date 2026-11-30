// One sentence checker and one dictionary per page, shared by the sentence check and the page chat, so a
// sentence written in the chat is checked exactly like one typed in the Check box.
import { ai } from "../firebase.ts";
import { createChecker, type Checker } from "./check.ts";
import { Lexicon, type LexiconFile } from "../gate/lexicon.ts";
import { runGate } from "../gate/gate.ts";
import type { CheckPresentation } from "../gate/check-presentation.ts";
import lexiconUrl from "../../../lexicon/data/lexicon-fr.json?url";

let lexicon: Promise<Lexicon> | null = null;
// A failed load isn't kept, so the next check tries again.
export const loadLexicon = () => (lexicon ??= fetch(lexiconUrl).then((r) => r.json() as Promise<LexiconFile>).then((f) => new Lexicon(f)).catch((e) => {
  lexicon = null;
  throw e;
}));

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

// Checks run one at a time. The SDK keeps one Chrome session per model and destroys it when the next call on that
// model starts, so two checks at once (the Check box and a chat turn, or two right-clicks) would cut each other off.
let lane: Promise<unknown> = Promise.resolve();
function oneAtATime<T>(task: () => Promise<T>): Promise<T> {
  const run = lane.then(task, task);
  lane = run.catch(() => undefined);
  return run;
}

/** The sentence check as the Check box runs it: the model on the device, then the dictionary gate. */
export async function checkSentence(sentence: string): Promise<SentenceCheck> {
  const [c, lex] = await Promise.all([getChecker(), loadLexicon()]);
  const attempt = await oneAtATime(() => c.check(sentence));
  if (!attempt.ok) return { ok: false, error: attempt.error };
  if (attempt.inferenceSource !== "on_device") return { ok: false, error: "not available" };
  const { presentation } = runGate(sentence, attempt.raw, lex);
  return { ok: true, presentation, ms: attempt.ms, retried: attempt.retried };
}
