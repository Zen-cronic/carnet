// Scores voice-input runs against the bar in README.md. Pure functions; run-chrome.ts writes the runs and
// report.ts prints the tables.
import { normaliseWords, scoreTranscript, type WordScore } from "../../src/chat/words.ts";

export interface Sentence { id: string; topic: string; text: string; mistake?: string }

/** One transcription of one clip, as run-chrome.ts writes it (one JSON line each). */
export interface ClipResult {
  option: string;
  clip: string;
  sentence: string;
  voice: string;
  condition: string;
  heard: string;
  /** Time from the end of the speech to the transcript, in ms. */
  ms: number;
  error?: string;
  /** For two-pass options: the second transcript, and how much the two agreed (0 to 1). */
  second?: string;
  agreement?: number;
  flagged?: boolean;
  /** For speech recognition: the lowest confidence Chrome gave a final result (0 to 1). */
  confidence?: number | null;
}

export interface Summary {
  clips: number;
  medianWer: number;
  meanWer: number;
  exact: number;
  usable: number;
  usableShare: number;
  errors: number;
  p50ms: number;
  p90ms: number;
  /** Of the clips whose sentence has a learner's mistake, how many kept the mistake as said. */
  mistakesKept: number;
  mistakeClips: number;
}

export function quantile(xs: number[], q: number): number {
  if (!xs.length) return NaN;
  const s = [...xs].sort((a, b) => a - b);
  const i = (s.length - 1) * q;
  const lo = Math.floor(i);
  const hi = Math.ceil(i);
  return s[lo] + (s[hi] - s[lo]) * (i - lo);
}

/** True when the mistake's words appear in order in the transcript. */
export function keepsMistake(mistake: string, heard: string): boolean {
  const m = normaliseWords(mistake);
  const h = normaliseWords(heard);
  for (let i = 0; i + m.length <= h.length; i++) if (m.every((w, k) => h[i + k] === w)) return true;
  return false;
}

export function scoreClip(s: Sentence, r: ClipResult): WordScore {
  return scoreTranscript(s.text, r.error ? "" : r.heard);
}

export function summarise(sentences: Map<string, Sentence>, results: ClipResult[]): Summary {
  const scores = results.map((r) => ({ r, s: sentences.get(r.sentence)!, w: scoreClip(sentences.get(r.sentence)!, r) }));
  const wers = scores.map((x) => x.w.wer);
  const usable = scores.filter((x) => x.w.usable).length;
  const withMistake = scores.filter((x) => x.s.mistake);
  const ok = results.filter((r) => !r.error);
  return {
    clips: results.length,
    medianWer: quantile(wers, 0.5),
    meanWer: wers.reduce((a, b) => a + b, 0) / (wers.length || 1),
    exact: scores.filter((x) => x.w.exact).length,
    usable,
    usableShare: results.length ? usable / results.length : 0,
    errors: results.length - ok.length,
    p50ms: quantile(ok.map((r) => r.ms), 0.5),
    p90ms: quantile(ok.map((r) => r.ms), 0.9),
    mistakesKept: withMistake.filter((x) => !x.r.error && keepsMistake(x.s.mistake!, x.r.heard)).length,
    mistakeClips: withMistake.length,
  };
}

/** The bar, written before any option was run (README.md, "The bar"). */
export const BAR = { medianWer: 0.10, cleanUsableShare: 14 / 20, noisyUsableShare: 12 / 20 };

export function passesBar(clean: Summary, noisy: Summary): boolean {
  return clean.medianWer <= BAR.medianWer && clean.usableShare >= BAR.cleanUsableShare && noisy.usableShare >= BAR.noisyUsableShare;
}
