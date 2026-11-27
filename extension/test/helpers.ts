import { readFileSync } from "node:fs";
import { Lexicon } from "../src/gate/lexicon.ts";
import { AnswerChecker, type CheckResult, type GrammarFact, type Mistake } from "../src/gate/answer-checker.ts";
import { CheckPresentation } from "../src/gate/check-presentation.ts";

export const lex = new Lexicon(JSON.parse(readFileSync(new URL("../../lexicon/data/lexicon-fr.json", import.meta.url), "utf8")));
export const fact = (kind: string, word: string, value: string, tense = "", person = 0): GrammarFact => ({ kind, word, value, tense, person });
export const mistake = (span: string, type: string, facts: GrammarFact[], correction: string, explanation: string): Mistake => ({ span, type, facts, correction, explanation });
export function present(input: string, corrected: string, mistakes: Mistake[] = []): CheckPresentation {
  const answer: CheckResult = { corrected, mistakes };
  const { checked, report } = AnswerChecker.check(answer, lex);
  return new CheckPresentation(input, checked, report, lex);
}
export const text = (s: string) => ({ kind: "text" as const, text: s });
export const change = (wrong: string, right: string) => ({ kind: "change" as const, wrong, right });
export const kept = (s: string) => ({ kind: "kept" as const, text: s });
export const stripFact = <T extends { fact?: unknown }>(l: T) => { const { fact: _f, ...rest } = l; return rest; };
