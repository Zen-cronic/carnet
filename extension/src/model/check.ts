// One sentence check, as measured on the held-out test set: Firebase AI Logic, InferenceMode.ONLY_ON_DEVICE,
// Chrome's built-in model, a fresh session per call (the SDK creates one per generateContent), the iPhone's
// instructions as the system prompt and the CheckResult schema as the responseConstraint. Greedy settings when
// Chrome accepts them; one retry with Chrome's default sampling after an answer that can't be decoded. Then the
// dictionary gate decides what the screen shows. There is no cloud route: if the model can't run here, the
// check fails and says so.
import { getGenerativeModel, InferenceMode, type AI, type GenerativeModel, type LanguageModelCreateOptions } from "firebase/ai";
import { INSTRUCTIONS, userPrompt, CHECK_RESULT_SCHEMA, LANGUAGES, LANGUAGES_FALLBACK, GREEDY } from "./prompt.ts";
import type { CheckResult } from "../gate/answer-checker.ts";

export interface BuiltIn {
  availability(o?: unknown): Promise<string>;
  create(o?: unknown): Promise<{ destroy(): void }>;
}
export const builtIn = (): BuiltIn | undefined => (globalThis as unknown as { LanguageModel?: BuiltIn }).LanguageModel;

export type Decoded = { ok: true; value: CheckResult } | { ok: false; why: string };

/** The answer must have the CheckResult shape; anything else counts as a decoding failure. */
export function decode(raw: string): Decoded {
  let v: any;
  try { v = JSON.parse(raw); } catch (e) { return { ok: false, why: `JSON: ${(e as Error).message}` }; }
  if (!v || typeof v.corrected !== "string" || !Array.isArray(v.mistakes)) return { ok: false, why: "shape: corrected/mistakes" };
  for (const m of v.mistakes) {
    if (!m || typeof m.span !== "string" || typeof m.type !== "string" || typeof m.correction !== "string" || typeof m.explanation !== "string" || !Array.isArray(m.facts)) return { ok: false, why: "shape: mistake" };
    for (const f of m.facts) if (!f || typeof f.kind !== "string" || typeof f.word !== "string" || typeof f.value !== "string" || typeof f.tense !== "string" || typeof f.person !== "number") return { ok: false, why: "shape: fact" };
  }
  return { ok: true, value: v as CheckResult };
}

/** The four states Chrome reports for its built-in model, plus a browser that has no Prompt API at all. */
export type ModelState = "no-api" | "unavailable" | "downloadable" | "downloading" | "available";

/** The state for the languages the check uses (French and English), or the French-only fallback. */
export async function modelState(lm: BuiltIn | undefined = builtIn()): Promise<ModelState> {
  if (!lm) return "no-api";
  const primary = await lm.availability(LANGUAGES);
  if (primary === "available") return "available";
  const fallback = await lm.availability(LANGUAGES_FALLBACK);
  for (const s of ["available", "downloading", "downloadable"] as const) if (primary === s || fallback === s) return s;
  return "unavailable";
}

export interface Checker {
  greedy: boolean;
  languages: typeof LANGUAGES | typeof LANGUAGES_FALLBACK;
  check(text: string): Promise<CheckAttempt>;
}

export type CheckAttempt =
  | { ok: true; raw: CheckResult; inferenceSource: string | null; retried: boolean; ms: number }
  | { ok: false; error: string; ms: number };

/** The language options for the check: French and English, unless only the French-only fallback can run now.
 * A model that still has to be downloaded gets the measured pair, not the fallback. */
export async function checkLanguages(lm: BuiltIn): Promise<typeof LANGUAGES | typeof LANGUAGES_FALLBACK> {
  const primary = await lm.availability(LANGUAGES);
  if (primary === "available") return LANGUAGES;
  if ((await lm.availability(LANGUAGES_FALLBACK)) === "available") return LANGUAGES_FALLBACK;
  return primary === "downloadable" || primary === "downloading" ? LANGUAGES : LANGUAGES_FALLBACK;
}

/** Builds the two models the measured run used. `onProgress` reports a model download (0 to 1). */
export async function createChecker(ai: AI, onProgress?: (p: number) => void, lm: BuiltIn | undefined = builtIn()): Promise<Checker> {
  if (!lm) throw new Error("No LanguageModel in this browser");
  const languages = await checkLanguages(lm);
  const base = { ...languages, initialPrompts: [{ role: "system", content: [{ type: "text", value: INSTRUCTIONS }] }] };
  const make = (g: boolean): GenerativeModel => getGenerativeModel(ai, {
    mode: InferenceMode.ONLY_ON_DEVICE,
    onDeviceParams: {
      createOptions: { ...base, ...(g ? GREEDY : {}) } as unknown as LanguageModelCreateOptions,
      promptOptions: { responseConstraint: CHECK_RESULT_SCHEMA },
    },
  });
  const retry = make(false); // The iPhone retries once with seeded sampling; Chrome has no seed, so default sampling.
  // Download first, with progress. A create() while the model is still downloadable would start the download
  // itself and report nothing until it ends.
  await retry.initializeDeviceModel((p) => onProgress?.(p));
  // Sampling pre-flight: a session is created and destroyed, nothing is prompted.
  let greedy: boolean;
  try {
    const s = await lm.create({ ...languages, ...GREEDY });
    s.destroy();
    greedy = true;
  } catch {
    greedy = false;
  }
  const first = make(greedy);
  return {
    greedy,
    languages,
    async check(text: string): Promise<CheckAttempt> {
      const t0 = performance.now();
      let lastError: string | null = null;
      for (const [n, model] of [first, retry].entries()) {
        try {
          const res = await model.generateContent(userPrompt(text));
          const d = decode(res.response.text());
          if (d.ok) return { ok: true, raw: d.value, inferenceSource: res.response.inferenceSource ?? null, retried: n === 1, ms: Math.round(performance.now() - t0) };
          lastError = "decodingFailure";
        } catch (e) {
          lastError = `${(e as Error).name}: ${(e as Error).message}`;
        }
      }
      return { ok: false, error: lastError ?? "no answer", ms: Math.round(performance.now() - t0) };
    },
  };
}
