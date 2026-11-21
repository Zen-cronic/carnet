// Compares the three challenge-review orders (eval/prereg/var-latency-2026-11-21.md) and applies the
// pre-registered decision rule: a variant replaces the baseline only if it keeps the accuracy bars and
// brings the median to 12 s or less.
import { scoreChallenge, CHALLENGE_BAR, type ChallengeCaseSet, type ChallengeRun } from "./challenge.ts";
import { median } from "./lib.ts";

export const LATENCY_BAR = { ...CHALLENGE_BAR, medianMsMax: 12_000 };

export interface LatencyRun extends ChallengeRun {
  order?: string;
  startedAt?: string;
  finishedAt?: string;
}

export interface OrderScore {
  order: string;
  overturned: number;
  upheld: number;
  wrongFacts: number;
  /** Cases that ended with no answer from any model. */
  failed: number;
  /** Over all cases; null when a case has no time (the run did not finish). */
  medianMs: number | null;
  p90Ms: number | null;
  /** The model whose answer was shown, per case ("none" when no model answered). */
  modelMix: Record<string, number>;
  /** Cases where more than one model was asked. */
  multiModel: number;
  startedAt: string | null;
  finishedAt: string | null;
  checks: { a_overturn: boolean; b_uphold: boolean; c_wrongFacts: boolean; d_median: boolean };
  pass: boolean;
}

/** Nearest-rank percentile: the ceil(p * n)-th smallest value. */
export function percentile(xs: number[], p: number): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  return s[Math.max(0, Math.ceil(p * s.length) - 1)];
}

export function scoreOrder(set: ChallengeCaseSet, run: LatencyRun, order = run.order ?? "?"): OrderScore {
  const s = scoreChallenge(set, run);
  const times: number[] = [];
  let complete = true;
  const modelMix: Record<string, number> = {};
  let multiModel = 0;
  for (const c of set.cases) {
    const r = run.results.find((x) => x.id === c.id);
    if (typeof r?.milliseconds === "number") times.push(r.milliseconds);
    else complete = false;
    const answered = r && (r.outcome === "stands" || r.outcome === "overturned" || r.outcome === "inconclusive") ? (r.model ?? "unknown") : "none";
    modelMix[answered] = (modelMix[answered] ?? 0) + 1;
    if (new Set((r?.attempts ?? []).map((a) => a.model)).size > 1) multiModel++;
  }
  const medianMs = complete ? median(times) : null;
  const checks = {
    ...s.checks,
    d_median: medianMs !== null && medianMs <= LATENCY_BAR.medianMsMax,
  };
  return {
    order,
    overturned: s.overturned,
    upheld: s.upheld,
    wrongFacts: s.wrongFacts,
    failed: s.failed,
    medianMs,
    p90Ms: complete ? percentile(times, 0.9) : null,
    modelMix,
    multiModel,
    startedAt: run.startedAt ?? null,
    finishedAt: run.finishedAt ?? null,
    checks,
    pass: Object.values(checks).every(Boolean),
  };
}

export interface Decision {
  adopted: string;
  why: string;
}

/** The pre-registered rule. `baseline` is A; `candidates` are B and C, in that order (B wins a full tie). */
export function decide(baseline: OrderScore, candidates: OrderScore[]): Decision {
  const passing = candidates.filter((c) => c.pass);
  if (passing.length === 0) {
    const failed = candidates
      .map((c) => `${c.order} failed ${Object.entries(c.checks).filter(([, v]) => !v).map(([k]) => k).join(", ")}`)
      .join("; ");
    return { adopted: baseline.order, why: `no variant passed every bar (${failed}); ${baseline.order} stays` };
  }
  const best = [...passing].sort(
    (a, b) =>
      a.medianMs! - b.medianMs! ||
      b.overturned + b.upheld - (a.overturned + a.upheld) ||
      candidates.indexOf(a) - candidates.indexOf(b),
  )[0];
  const others = passing.filter((c) => c !== best).map((c) => `${c.order} also passed at ${(c.medianMs! / 1000).toFixed(1)} s`);
  return {
    adopted: best.order,
    why: `${best.order} passed every bar with the lowest median (${(best.medianMs! / 1000).toFixed(1)} s)${others.length ? "; " + others.join("; ") : ""}`,
  };
}

/** "2026-11-21 14:05 EST" in Toronto time (EST or EDT as the date has it). */
export function eastern(iso: string | null): string {
  if (!iso) return "unknown";
  const d = new Date(iso);
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Toronto",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
    timeZoneName: "short",
  }).formatToParts(d);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  return `${get("year")}-${get("month")}-${get("day")} ${get("hour")}:${get("minute")} ${get("timeZoneName")}`;
}
