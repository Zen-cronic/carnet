// Scores a speaking-dictation run (eval/prereg/speaking-2026-11-21.md) against eval/speaking/questions.json.

export interface Question {
  id: string;
  scenario: string;
  form: "est_ce_que" | "inversion" | "intonation_wh" | "intonation_yesno";
  marker: string;
  text: string;
}

export interface QuestionSet {
  questions: Question[];
}

/** One clip as the app exports it. */
export interface ClipResult {
  id: string;
  transcript: string;
  /** From the end of the audio to the final transcript; null when it failed. */
  latencyMs: number | null;
  error?: string | null;
  hasWordTimings?: boolean;
}

/** One engine × locale × voice set. */
export interface SpeakingRunPart {
  engine: string;
  locale: string;
  voice: string;
  /** Why the engine could not run here, when it couldn't; then `clips` is empty. */
  unavailable?: string | null;
  clips: ClipResult[];
}

export interface SpeakingRun {
  device?: string;
  availability?: unknown;
  parts: SpeakingRunPart[];
}

export const SPEAKING_BAR = { werMax: 0.15, formMin: 12, medianLatencyMsMax: 2000 };

/** Lower case, NFC, apostrophes split, hyphens to spaces, other punctuation removed. Accents kept. */
export function normalize(s: string): string {
  return s
    .normalize("NFC")
    .toLowerCase()
    .replace(/[’‘ʼ`]/g, "'")
    .replace(/'/g, "' ")
    .replace(/[-‑–—]/g, " ")
    .replace(/[.,;:!?¿¡«»"“”()\[\]…]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

export function words(s: string): string[] {
  const n = normalize(s);
  return n === "" ? [] : n.split(" ");
}

/** Levenshtein distance over words. */
export function wordEdits(ref: string[], hyp: string[]): number {
  let prev = Array.from({ length: hyp.length + 1 }, (_, j) => j);
  for (let i = 1; i <= ref.length; i++) {
    const cur = [i];
    for (let j = 1; j <= hyp.length; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ref[i - 1] === hyp[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[hyp.length];
}

/** Whether the question form survived in the transcript (pre-registered markers). */
export function formPreserved(q: Question, transcript: string): boolean {
  if (q.form === "intonation_yesno") return transcript.includes("?");
  const marker = normalize(q.marker);
  return ` ${normalize(transcript)} `.includes(` ${marker}`);
}

export function median(xs: number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

export interface PartScore {
  engine: string;
  locale: string;
  voice: string;
  unavailable: string | null;
  wer: number | null;
  formPreserved: number;
  questionMarks: number;
  medianLatencyMs: number | null;
  errors: number;
  hasWordTimings: boolean;
  clips: { id: string; wer: number; form: boolean; questionMark: boolean; latencyMs: number | null; transcript: string }[];
  passes: { wer: boolean; form: boolean; latency: boolean; all: boolean } | null;
}

export function scorePart(set: QuestionSet, part: SpeakingRunPart): PartScore {
  // An engine that failed on every clip never ran here (pre-registration: "not measurable"), it didn't score 0.
  const allFailed = part.clips.length > 0 && part.clips.every((c) => c.error);
  if (part.unavailable || part.clips.length === 0 || allFailed) {
    const why = part.unavailable ?? (allFailed ? `every clip failed: ${part.clips[0].error!.slice(0, 80)}` : "no clips");
    return { engine: part.engine, locale: part.locale, voice: part.voice, unavailable: why, wer: null, formPreserved: 0, questionMarks: 0, medianLatencyMs: null, errors: 0, hasWordTimings: false, clips: [], passes: null };
  }
  let edits = 0;
  let total = 0;
  const clips = set.questions.map((q) => {
    const c = part.clips.find((x) => x.id === q.id);
    const transcript = c && !c.error ? c.transcript : "";
    const ref = words(q.text);
    const e = wordEdits(ref, words(transcript));
    edits += e;
    total += ref.length;
    return { id: q.id, wer: e / ref.length, form: formPreserved(q, transcript), questionMark: transcript.includes("?"), latencyMs: c && !c.error ? c.latencyMs : null, transcript };
  });
  const wer = edits / total;
  const form = clips.filter((c) => c.form).length;
  const lat = median(clips.map((c) => c.latencyMs).filter((x): x is number => x !== null));
  const passes = { wer: wer <= SPEAKING_BAR.werMax, form: form >= SPEAKING_BAR.formMin, latency: lat !== null && lat <= SPEAKING_BAR.medianLatencyMsMax, all: false };
  passes.all = passes.wer && passes.form && passes.latency;
  return {
    engine: part.engine,
    locale: part.locale,
    voice: part.voice,
    unavailable: null,
    wer,
    formPreserved: form,
    questionMarks: clips.filter((c) => c.questionMark).length,
    medianLatencyMs: lat,
    errors: part.clips.filter((c) => c.error).length,
    hasWordTimings: part.clips.some((c) => c.hasWordTimings),
    clips,
    passes,
  };
}

export function scoreSpeaking(set: QuestionSet, run: SpeakingRun): PartScore[] {
  return run.parts.map((p) => scorePart(set, p));
}
