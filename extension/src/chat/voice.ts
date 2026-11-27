// Voice for the page chat, on this computer only.
// In: the learner's speech is recorded in the side panel and transcribed by Chrome's built-in model through
// the Prompt API directly (audio input). Firebase AI Logic 13.4.0's on-device path takes only text and
// images, so this one step skips it; the transcript then goes through the same chat and check as typed text.
// Chrome 158's model writes French speech down only roughly, so the transcript goes into the message box for
// the learner to correct before sending; it is never sent on its own.
// If Chrome's model can't take audio, Chrome's speech recognition is used only when it can run on the
// device (processLocally). Audio is never sent to a cloud speech service: with neither, voice input is off.
// Out: "Read aloud" uses speechSynthesis with a French voice installed on the computer (localService).

type Avail = string;
interface LM {
  availability(o?: unknown): Promise<Avail>;
  create(o?: unknown): Promise<{ prompt(input: unknown, o?: unknown): Promise<string>; destroy(): void }>;
}
interface SRStatic {
  new (): any;
  available?(o: { langs: string[]; processLocally: boolean }): Promise<Avail>;
  install?(o: { langs: string[]; processLocally: boolean }): Promise<boolean>;
}

const lm = () => (globalThis as unknown as { LanguageModel?: LM }).LanguageModel;
const sr = () => ((globalThis as any).SpeechRecognition ?? (globalThis as any).webkitSpeechRecognition) as SRStatic | undefined;

export const AUDIO_OPTIONS = {
  expectedInputs: [{ type: "text", languages: ["en", "fr"] }, { type: "audio" }],
  expectedOutputs: [{ type: "text", languages: ["fr"] }],
};
export const TRANSCRIBE_PROMPT = "Write down exactly what the speaker says in French. Reply with the words only, with no translation and no comment.";

export type VoiceRoute = "model-audio" | "local-recognition" | "none";

/** Which voice input this Chrome can do on the device, best first. */
export async function voiceRoute(): Promise<{ route: VoiceRoute; detail: string }> {
  const model = lm();
  if (model) {
    try {
      const a = await model.availability(AUDIO_OPTIONS);
      if (a === "available") return { route: "model-audio", detail: "Chrome's built-in model takes audio" };
    } catch { /* not supported: fall through */ }
  }
  const SR = sr();
  if (SR?.available) {
    try {
      const a = await SR.available({ langs: ["fr-FR"], processLocally: true });
      if (a === "available") return { route: "local-recognition", detail: "Chrome's speech recognition, on this computer" };
    } catch { /* fall through */ }
  }
  return { route: "none", detail: "This Chrome can't turn speech into text on the computer, so voice input is off. Nothing is sent to a cloud speech service." };
}

/** Records until `stop()` is called. Needs the microphone permission (see mic.html). */
export async function startRecording(): Promise<{ stop(): Promise<Blob> }> {
  const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  const rec = new MediaRecorder(stream);
  const chunks: Blob[] = [];
  rec.ondataavailable = (e) => { if (e.data.size) chunks.push(e.data); };
  rec.start();
  return {
    stop: () => new Promise((resolve) => {
      rec.onstop = () => { stream.getTracks().forEach((t) => t.stop()); resolve(new Blob(chunks, { type: rec.mimeType })); };
      rec.stop();
    }),
  };
}

/** The recording decoded to an AudioBuffer, which the Prompt API takes as audio input. */
async function toAudioBuffer(blob: Blob): Promise<AudioBuffer> {
  const ctx = new AudioContext();
  try { return await ctx.decodeAudioData(await blob.arrayBuffer()); } finally { void ctx.close(); }
}

/** Speech to text with Chrome's built-in model (Prompt API, audio input), on the device. */
export async function transcribeWithModel(blob: Blob): Promise<string> {
  const model = lm();
  if (!model) throw new Error("No LanguageModel in this browser");
  const session = await model.create(AUDIO_OPTIONS);
  try {
    const audio = await toAudioBuffer(blob);
    const text = await session.prompt([{ role: "user", content: [{ type: "audio", value: audio }, { type: "text", value: TRANSCRIBE_PROMPT }] }]);
    return cleanTranscript(text);
  } finally {
    session.destroy();
  }
}

/** Speech to text with Chrome's speech recognition, only with processLocally on. */
export function recognizeLocally(): { result: Promise<string>; stop(): void } {
  const SR = sr();
  if (!SR) throw new Error("No speech recognition in this browser");
  const r = new SR();
  r.lang = "fr-FR";
  r.processLocally = true;
  r.interimResults = false;
  r.maxAlternatives = 1;
  const result = new Promise<string>((resolve, reject) => {
    let text = "";
    r.onresult = (e: any) => { text = Array.from(e.results as ArrayLike<any>).map((x: any) => x[0].transcript).join(" "); };
    r.onerror = (e: any) => reject(new Error(e.error ?? "speech recognition error"));
    r.onend = () => resolve(cleanTranscript(text));
  });
  r.start();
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
