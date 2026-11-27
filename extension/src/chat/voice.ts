// Voice for the page chat, on this computer only.
// In: Chrome's own speech recognition with processLocally, which runs on the device. Chrome keeps its
// French speech model as a separate download (once, from Google); until it is there, Speak offers the
// download instead. Measured on 20 everyday sentences (eval/voice/), it writes clear speech down far more
// accurately than the built-in model's audio input, and the words appear while the learner speaks.
// Fallback: if this Chrome has no on-device speech recognition, the recording goes to Chrome's built-in
// model through the Prompt API directly (audio input; Firebase AI Logic 13.4.0's on-device path takes only
// text and images). That model invents plausible French from silence, so a recording without sound is
// never sent to it, and it transcribes twice so a transcript the two passes disagree on is marked unclear.
// Either way the transcript goes into the message box for the learner to correct before sending; it is
// never sent on its own. Audio is never sent to a cloud speech service: with neither route, voice is off.
// Out: "Read aloud" uses speechSynthesis with a French voice installed on the computer (localService).

import { agreement } from "./words.ts";

type Avail = string;
interface LM {
  availability(o?: unknown): Promise<Avail>;
  create(o?: unknown): Promise<{ prompt(input: unknown, o?: unknown): Promise<string>; destroy(): void }>;
}
interface SRStatic {
  new (): any;
  available?(o: typeof SPEECH_PACK): Promise<Avail>;
  install?(o: typeof SPEECH_PACK): Promise<boolean>;
}
/** Chrome's French speech model, on the device. */
export const SPEECH_PACK = { langs: ["fr-FR"], processLocally: true };

const lm = () => (globalThis as unknown as { LanguageModel?: LM }).LanguageModel;
const sr = () => ((globalThis as any).SpeechRecognition ?? (globalThis as any).webkitSpeechRecognition) as SRStatic | undefined;

export const AUDIO_OPTIONS = {
  expectedInputs: [{ type: "text", languages: ["en", "fr"] }, { type: "audio" }],
  expectedOutputs: [{ type: "text", languages: ["fr"] }],
};
export const TRANSCRIBE_PROMPT = "Write down exactly what the speaker says in French. Reply with the words only, with no translation and no comment.";

export type VoiceRoute = "local-recognition" | "get-recognition" | "model-audio" | "none";

/** Which voice input this Chrome can do on the device, best first. */
export async function voiceRoute(): Promise<{ route: VoiceRoute; detail: string }> {
  const SR = sr();
  let downloadable = false;
  if (SR?.available) {
    try {
      const a = await SR.available(SPEECH_PACK);
      if (a === "available") return { route: "local-recognition", detail: "Chrome's speech recognition, on this computer" };
      downloadable = a === "downloadable" || a === "downloading";
    } catch { /* not supported: fall through */ }
  }
  if (downloadable && SR?.install) return { route: "get-recognition", detail: "Chrome's French speech recognition is a separate download" };
  const model = lm();
  if (model) {
    try {
      const a = await model.availability(AUDIO_OPTIONS);
      if (a === "available") return { route: "model-audio", detail: "Chrome's built-in model takes audio" };
    } catch { /* not supported: fall through */ }
  }
  return { route: "none", detail: "This Chrome can't turn speech into text on the computer, so voice input is off. Nothing is sent to a cloud speech service." };
}

/** Asks Chrome to download its French speech model (needs a click). True once it is ready. */
export async function getFrenchSpeech(): Promise<boolean> {
  const SR = sr();
  if (!SR?.install || !SR.available) return false;
  const ok = await SR.install(SPEECH_PACK);
  return ok && (await SR.available(SPEECH_PACK)) === "available";
}

/** The loudest sample in a recording, from 0 to 1. */
export function peakLevel(samples: ArrayLike<number>): number {
  let peak = 0;
  for (let i = 0; i < samples.length; i++) peak = Math.max(peak, Math.abs(samples[i]));
  return peak;
}

/** Below this the recording is treated as silence (a muted or wrong microphone). */
export const SILENCE = 0.01;

/** Records until `stop()` is called, and keeps the loudest level heard. Needs the microphone permission
 * (see mic.html). */
export async function startRecording(): Promise<{ stop(): Promise<{ blob: Blob; peak: number }> }> {
  const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  const rec = new MediaRecorder(stream);
  const chunks: Blob[] = [];
  const ctx = new AudioContext();
  const meter = ctx.createAnalyser();
  ctx.createMediaStreamSource(stream).connect(meter);
  const frame = new Float32Array(meter.fftSize);
  let peak = 0;
  const timer = setInterval(() => { meter.getFloatTimeDomainData(frame); peak = Math.max(peak, peakLevel(frame)); }, 50);
  rec.ondataavailable = (e) => { if (e.data.size) chunks.push(e.data); };
  rec.start();
  return {
    stop: () => new Promise((resolve) => {
      rec.onstop = () => {
        clearInterval(timer);
        void ctx.close();
        stream.getTracks().forEach((t) => t.stop());
        resolve({ blob: new Blob(chunks, { type: rec.mimeType }), peak });
      };
      rec.stop();
    }),
  };
}

/** The recording decoded to an AudioBuffer, which the Prompt API takes as audio input. */
async function toAudioBuffer(blob: Blob): Promise<AudioBuffer> {
  const ctx = new AudioContext();
  try { return await ctx.decodeAudioData(await blob.arrayBuffer()); } finally { void ctx.close(); }
}

/** Two model transcripts of one recording that share less than this of their words: shown as unclear. */
export const AGREE = 0.8;

/** Speech to text with Chrome's built-in model (Prompt API, audio input), on the device. The recording is
 * transcribed twice; when the two disagree, the transcript is marked unclear (in the voice test, 60 of the
 * 63 transcripts marked this way had two or more words wrong). A silent recording comes back empty without
 * going to the model. */
export async function transcribeWithModel(recording: { blob: Blob; peak: number }): Promise<{ text: string; unclear: boolean }> {
  if (recording.peak < SILENCE) return { text: "", unclear: false };
  const model = lm();
  if (!model) throw new Error("No LanguageModel in this browser");
  const audio = await toAudioBuffer(recording.blob);
  const once = async () => {
    const session = await model.create(AUDIO_OPTIONS);
    try {
      return cleanTranscript(await session.prompt([{ role: "user", content: [{ type: "audio", value: audio }, { type: "text", value: TRANSCRIBE_PROMPT }] }]));
    } finally {
      session.destroy();
    }
  };
  const [a, b] = await Promise.all([once(), once()]);
  return { text: a, unclear: agreement(a, b) < AGREE };
}

/** Everything Chrome has heard so far as one line: its settled words, then the words still changing. */
export function joinResults(results: ArrayLike<ArrayLike<{ transcript: string }>>): string {
  const t = cleanTranscript(Array.from(results, (r) => r[0]?.transcript ?? "").join(" "));
  return t.charAt(0).toLocaleUpperCase("fr") + t.slice(1);
}

/** Chrome's recognition writes no punctuation: end the sentence so it reads as one in the message box. */
export function endSentence(text: string): string {
  return !text || /[.!?…]$/.test(text) ? text : `${text}.`;
}

/** Speech to text with Chrome's speech recognition, only with processLocally on. It listens until `stop()`
 * (pauses don't end it) and reports the words as they come in. With a microphone track it listens to that
 * track; otherwise to the default microphone. */
export function recognizeLocally(track?: MediaStreamTrack, onWords?: (text: string) => void): { result: Promise<string>; stop(): void } {
  const SR = sr();
  if (!SR) throw new Error("No speech recognition in this browser");
  const r = new SR();
  r.lang = "fr-FR";
  r.processLocally = true;
  r.continuous = true;
  r.interimResults = true;
  r.maxAlternatives = 1;
  const result = new Promise<string>((resolve, reject) => {
    let text = "";
    let failed = false;
    r.onresult = (e: any) => { text = joinResults(e.results); onWords?.(text); };
    // No speech is an empty transcript, not a failure; the panel says it didn't catch any words.
    r.onerror = (e: any) => { if (e.error !== "no-speech" && e.error !== "aborted") { failed = true; reject(new Error(e.error ?? "speech recognition error")); } };
    r.onend = () => { if (!failed) resolve(endSentence(text)); };
  });
  if (track) r.start(track); else r.start();
  return { result, stop: () => r.stop() };
}

/** Model transcripts sometimes come back quoted or with a label; keep the words only. */
export function cleanTranscript(text: string): string {
  return text.replace(/^\s*(?:transcription|transcript)\s*:\s*/i, "").replace(/^["«»\s]+|["«»\s]+$/g, "").replace(/\s+/g, " ").trim();
}

/** A French voice installed on this computer, if there is one (never a network voice). */
export function localFrenchVoice(voices: SpeechSynthesisVoice[] = speechSynthesis.getVoices()): SpeechSynthesisVoice | null {
  const fr = voices.filter((v) => v.lang.toLowerCase().startsWith("fr") && v.localService);
  return fr.find((v) => v.lang === "fr-FR") ?? fr[0] ?? null;
}

/** Chrome fills its voice list a moment after the page loads. */
/** Chrome fills its voice list a moment after the page loads, network voices first, so wait (up to `ms`)
 * until the computer's own voices are in it. */
export function voicesReady(ms = 3000): Promise<SpeechSynthesisVoice[]> {
  const local = () => speechSynthesis.getVoices().some((v) => v.localService);
  if (local()) return Promise.resolve(speechSynthesis.getVoices());
  return new Promise((resolve) => {
    const done = () => { speechSynthesis.removeEventListener("voiceschanged", check); resolve(speechSynthesis.getVoices()); };
    const check = () => { if (local()) done(); };
    speechSynthesis.addEventListener("voiceschanged", check);
    setTimeout(done, ms);
  });
}

export function readAloud(text: string): boolean {
  const voice = localFrenchVoice();
  if (!voice) return false;
  speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text);
  u.voice = voice;
  u.lang = voice.lang;
  u.rate = 0.95;
  speechSynthesis.speak(u);
  return true;
}
