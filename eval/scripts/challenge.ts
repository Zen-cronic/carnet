// Scores a challenge-review run (eval/prereg/var-challenge-2026-11-20.md) against eval/challenge/cases.json.
import { checkFact, median, norm, textFacts, type ModelFact } from "./lib.ts";

export interface ChallengeCase {
  id: string;
  kind: "wrong_call" | "right_call";
  sentence: string;
  corrected: string;
  call: { wrong: string; right: string; facts: ModelFact[]; explanation: string };
  expected: { outcome: "overturned" | "stands"; right: string[]; fact: ModelFact | null };
}

export interface ChallengeCaseSet {
  cases: ChallengeCase[];
}

/** One case as the app exports it. */
export interface ChallengeResult {
  id: string;
  /** stands | overturned | inconclusive | failed | queued */
  outcome: string;
  /** The words the review settles on, as shown. */
  shownRight?: string | null;
  /** Facts on the review result after the dictionary check. */
  shownFacts?: (ModelFact & { status?: string })[];
  /** Model prose shown as text (not behind the "not checked" disclosure). */
  shownExplanation?: string | null;
  model?: string | null;
  modelVersion?: string | null;
  attempts?: { model: string; outcome: string; milliseconds: number }[];
  milliseconds?: number | null;
  records?: { status: string }[];
  error?: string | null;
}

export interface ChallengeRun {
  project?: string;
  results: ChallengeResult[];
}

export interface CaseScore {
  id: string;
  kind: string;
  outcome: string;
  shownRight: string | null;
  pass: boolean;
  wrongFacts: { fact: ModelFact; expected?: string }[];
  milliseconds: number | null;
  model: string | null;
  attempts: string;
}

export const CHALLENGE_BAR = { overturnMin: 4, upholdMin: 4, wrongFactsMax: 0 };

/** Case, typographic apostrophes, spacing and punctuation at either end don't count. */
export function sameWords(a: string, b: string): boolean {
  const clean = (s: string) => norm(s).replace(/^[\s.,;:!?«»"()]+|[\s.,;:!?«»"()]+$/g, "");
  return clean(a) === clean(b);
}

export function scoreChallenge(set: ChallengeCaseSet, run: ChallengeRun) {
  const scores: CaseScore[] = [];
  for (const c of set.cases) {
    const r = run.results.find((x) => x.id === c.id);
    const outcome = r?.outcome ?? "missing";
    const shownRight = r?.shownRight ?? null;
    let pass: boolean;
    if (c.kind === "wrong_call") {
      pass = outcome === "overturned" && shownRight !== null && c.expected.right.some((w) => sameWords(w, shownRight));
    } else {
      pass = outcome === "stands";
    }
    const facts: ModelFact[] = [...(r?.shownFacts ?? [])];
    if (r?.shownExplanation) facts.push(...textFacts(r.shownExplanation));
    const wrongFacts = facts
      .map((f) => ({ fact: f, check: checkFact(f) }))
      .filter((x) => x.check.verdict === "wrong")
      .map((x) => ({ fact: x.fact, expected: x.check.expected }));
    scores.push({
      id: c.id,
      kind: c.kind,
      outcome,
      shownRight,
      pass,
      wrongFacts,
      milliseconds: r?.milliseconds ?? null,
      model: r?.modelVersion ?? r?.model ?? null,
      attempts: (r?.attempts ?? []).map((a) => `${a.model}:${a.outcome}`).join(", "),
    });
  }
  const wrong = scores.filter((s) => s.kind === "wrong_call");
  const right = scores.filter((s) => s.kind === "right_call");
  const overturned = wrong.filter((s) => s.pass).length;
  const upheld = right.filter((s) => s.pass).length;
  const wrongFacts = scores.reduce((n, s) => n + s.wrongFacts.length, 0);
  const times = scores.map((s) => s.milliseconds).filter((x): x is number => typeof x === "number");
  const gateActions = run.results.reduce(
    (n, r) => n + (r.records ?? []).filter((x) => x.status === "corrected" || x.status === "dropped").length,
    0,
  );
  const checks = {
    a_overturn: overturned >= CHALLENGE_BAR.overturnMin,
    b_uphold: upheld >= CHALLENGE_BAR.upholdMin,
    c_wrongFacts: wrongFacts <= CHALLENGE_BAR.wrongFactsMax,
  };
  return {
    cases: scores,
    overturned,
    upheld,
    wrongFacts,
    rightCallsOverturned: right.filter((s) => s.outcome === "overturned").length,
    inconclusive: scores.filter((s) => s.outcome === "inconclusive").length,
    failed: scores.filter((s) => !["stands", "overturned", "inconclusive"].includes(s.outcome)).length,
    gateActions,
    medianMs: median(times),
    checks,
    pass: Object.values(checks).every(Boolean),
  };
}
