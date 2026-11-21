// Scores the thinking-level check (eval/prereg/thinking-level-2026-11-21.md): one thinkingcheck export and
// the three plancheck exports it names. The decision rule below is the pre-registered one.
import { scoreRun, notebook, type PlanCheckFile } from "./plan.ts";

export const HYDROGEN = "gemini-4-hydrogen";
export const LEVELS = ["default", "LOW", "MEDIUM"] as const;
export type Level = (typeof LEVELS)[number];

export interface Attempt { model: string; outcome: string; milliseconds: number }

export interface ThinkingCheckFile {
  project?: string | null;
  rounds: number;
  startedAt: string;
  finishedAt?: string | null;
  timeZone: string;
  plans: { round: number; position: number; level: string; startedAt: string; milliseconds: number; model?: string | null; attempts: Attempt[]; error?: string | null }[];
  scenes: { level: string; position: number; startedAt: string; milliseconds: number; outcome: string; drafted: number; kept: number; error?: string | null }[];
  calls: { model: string; level: string; startedAt: string; milliseconds: number; error?: string | null }[];
  planFiles: Record<string, string>;
}

export const BAR = {
  /// The run is inconclusive when at least this share of all hydrogen attempts returned HTTP 429.
  inconclusive429Share: 0.5,
  /// With equal answer counts, a level wins on speed only if its hydrogen median is at most this share of the default's.
  fasterShare: 0.75,
  /// A scene draft that answered must keep at least this many of its 6 scenes after the code review.
  sceneKeptMin: 5,
  /// The plan check's own time bar, per level.
  planMedianMsMax: 60_000,
};

export interface LevelScore {
  level: Level;
  plans: number;
  plansByHydrogen: number;
  plansCompleted: number;
  sceneAnswered: boolean;
  sceneKept: number;
  sceneDrafted: number;
  sceneMs: number | null;
  answered: number;
  outOf: number;
  hydrogenAttempts: number;
  hydrogen429: number;
  hydrogenTimeouts: number;
  hydrogenOtherFailures: number;
  hydrogenOkMedianMs: number | null;
  planMedianMs: number | null;
  foreignRules: number;
  wrongFacts: number;
  countMismatches: number;
  barsHold: boolean;
}

export function median(xs: number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

export function scoreLevel(level: Level, check: ThinkingCheckFile, planFile: PlanCheckFile): LevelScore {
  const book = notebook(planFile);
  const runs = planFile.runs.map((r) => scoreRun(planFile, r, book));
  const planRows = check.plans.filter((p) => p.level === level);
  const scene = check.scenes.find((s) => s.level === level);
  const hydrogenAttempts = [
    ...planRows.flatMap((p) => p.attempts.filter((a) => a.model === HYDROGEN)),
    ...(scene ? [{ model: HYDROGEN, outcome: scene.outcome === "bad json" ? "bad json" : scene.outcome, milliseconds: scene.milliseconds }] : []),
  ];
  const okMs = hydrogenAttempts.filter((a) => a.outcome === "ok").map((a) => a.milliseconds);
  const plansByHydrogen = planRows.filter((p) => p.model === HYDROGEN).length;
  const sceneAnswered = !!scene && scene.outcome === "ok" && scene.kept >= 1;
  const completed = runs.filter((r) => !r.failed);
  const foreignRules = completed.reduce((a, r) => a + r.foreignRules.length, 0);
  const wrongFacts = completed.reduce((a, r) => a + r.wrongFacts.length, 0);
  const countMismatches = completed.reduce((a, r) => a + r.countMismatches.length, 0);
  const planMedianMs = median(planRows.map((p) => p.milliseconds));
  return {
    level,
    plans: planRows.length,
    plansByHydrogen,
    plansCompleted: completed.length,
    sceneAnswered,
    sceneKept: scene?.kept ?? 0,
    sceneDrafted: scene?.drafted ?? 0,
    sceneMs: scene ? scene.milliseconds : null,
    answered: plansByHydrogen + (sceneAnswered ? 1 : 0),
    outOf: planRows.length + (scene ? 1 : 0),
    hydrogenAttempts: hydrogenAttempts.length,
    hydrogen429: hydrogenAttempts.filter((a) => a.outcome === "http 429").length,
    hydrogenTimeouts: hydrogenAttempts.filter((a) => a.outcome === "timeout").length,
    hydrogenOtherFailures: hydrogenAttempts.filter((a) => a.outcome !== "ok" && a.outcome !== "http 429" && a.outcome !== "timeout").length,
    hydrogenOkMedianMs: median(okMs),
    planMedianMs,
    foreignRules,
    wrongFacts,
    countMismatches,
    barsHold: completed.length === planRows.length && foreignRules === 0 && wrongFacts === 0 && countMismatches === 0
      && planMedianMs !== null && planMedianMs <= BAR.planMedianMsMax,
  };
}

export interface Decision {
  inconclusive: boolean;
  share429: number;
  level: Level;
  reason: string;
  candidates: Level[];
}

/// The pre-registered rule. LOW or MEDIUM replaces the default only when it answers more often (or as often
/// and clearly faster) with every plan bar holding and a scene draft as good; otherwise the key stays "".
export function decide(scores: LevelScore[]): Decision {
  const all = scores.reduce((a, s) => a + s.hydrogenAttempts, 0);
  const n429 = scores.reduce((a, s) => a + s.hydrogen429, 0);
  const share429 = all === 0 ? 1 : n429 / all;
  const base = scores.find((s) => s.level === "default")!;
  if (share429 >= BAR.inconclusive429Share) {
    return { inconclusive: true, share429, level: "default", candidates: [], reason: `inconclusive: ${n429} of ${all} hydrogen attempts were HTTP 429 (bar: under ${BAR.inconclusive429Share * 100}%); the key stays ""` };
  }
  const why: string[] = [];
  const candidates = scores.filter((s) => s.level !== "default").filter((s) => {
    const fail: string[] = [];
    if (!s.barsHold) fail.push("a plan bar failed");
    if (s.sceneAnswered && s.sceneKept < BAR.sceneKeptMin) fail.push(`scene draft kept ${s.sceneKept} of ${s.sceneDrafted}`);
    const more = s.answered >= base.answered + 1;
    const faster = s.answered === base.answered && s.answered >= 2 && s.hydrogenOkMedianMs !== null && base.hydrogenOkMedianMs !== null
      && s.hydrogenOkMedianMs <= BAR.fasterShare * base.hydrogenOkMedianMs;
    if (!more && !faster) fail.push(`answered ${s.answered}/${s.outOf} vs default ${base.answered}/${base.outOf}, not clearly faster`);
    if (fail.length) why.push(`${s.level}: ${fail.join("; ")}`);
    return fail.length === 0;
  });
  if (candidates.length === 0) {
    return { inconclusive: false, share429, level: "default", candidates: [], reason: `no level beat the default (${why.join(" | ")}); the key stays ""` };
  }
  candidates.sort((a, b) =>
    b.answered - a.answered
    || (a.hydrogenOkMedianMs ?? Infinity) - (b.hydrogenOkMedianMs ?? Infinity)
    || (a.level === "MEDIUM" ? -1 : 1));
  const w = candidates[0];
  return {
    inconclusive: false, share429, level: w.level, candidates: candidates.map((c) => c.level),
    reason: `${w.level} answered ${w.answered}/${w.outOf} (default ${base.answered}/${base.outOf}), hydrogen median ${fmt(w.hydrogenOkMedianMs)} (default ${fmt(base.hydrogenOkMedianMs)}), every plan bar held`,
  };
}

export function fmt(ms: number | null): string {
  return ms === null ? "n/a" : `${(ms / 1000).toFixed(1)} s`;
}
