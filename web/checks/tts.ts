import { getGenerativeModel, ResponseModality } from "firebase/ai";
import { ai } from "../src/firebase";
import { describeError, type ErrorSummary } from "../src/describe-error";

const TEXT_MODEL = "gemini-3.8-flash";
const SPEECH_MODEL = "gemini-3.8-flash-tts";
const SPEECH_MODEL_LITE = "gemini-3.8-flash-lite-tts";
const SENTENCE = "Je suis allée au marché hier.";

interface CallResult {
  model: string;
  ok: boolean;
  ms: number;
  text?: string;
  mimeType?: string;
  audioBytes?: number;
  error?: ErrorSummary;
}

const params = new URLSearchParams(location.search);
const out = document.querySelector<HTMLPreElement>("#out")!;
const player = document.querySelector<HTMLAudioElement>("#player")!;

function show(value: unknown) {
  out.textContent = JSON.stringify(value, null, 2);
}

async function textCall(modelName: string): Promise<CallResult> {
  const started = performance.now();
  try {
    const model = getGenerativeModel(ai, { model: modelName });
    const result = await model.generateContent(
      "Answer with one French word only: what is 'market' in French?",
    );
    return { model: modelName, ok: true, ms: Math.round(performance.now() - started), text: result.response.text() };
  } catch (e) {
    return { model: modelName, ok: false, ms: Math.round(performance.now() - started), error: describeError(e) };
  }
}

function base64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

// Gemini speech comes back as raw 16-bit PCM; wrap it in a WAV header to play it.
function pcmToWav(pcm: Uint8Array, sampleRate: number): Blob {
  const header = new ArrayBuffer(44);
  const v = new DataView(header);
  const writeStr = (offset: number, s: string) => [...s].forEach((c, i) => v.setUint8(offset + i, c.charCodeAt(0)));
  writeStr(0, "RIFF");
  v.setUint32(4, 36 + pcm.length, true);
  writeStr(8, "WAVE");
  writeStr(12, "fmt ");
  v.setUint32(16, 16, true);
  v.setUint16(20, 1, true);
  v.setUint16(22, 1, true);
  v.setUint32(24, sampleRate, true);
  v.setUint32(28, sampleRate * 2, true);
  v.setUint16(32, 2, true);
  v.setUint16(34, 16, true);
  writeStr(36, "data");
  v.setUint32(40, pcm.length, true);
  return new Blob([header, pcm as BlobPart], { type: "audio/wav" });
}

async function speechCall(modelName: string): Promise<CallResult> {
  const started = performance.now();
  try {
    const model = getGenerativeModel(ai, {
      model: modelName,
      generationConfig: {
        responseModalities: [ResponseModality.AUDIO],
        speechConfig: {
          languageCode: "fr-FR",
          voiceConfig: { prebuiltVoiceConfig: { voiceName: params.get("voice") ?? "Kore" } },
        },
      },
    });
    const result = await model.generateContent(SENTENCE);
    const part = result.response.candidates?.[0]?.content?.parts?.find((p) => "inlineData" in p && p.inlineData);
    const inline = part && "inlineData" in part ? part.inlineData : undefined;
    if (!inline) {
      return {
        model: modelName,
        ok: false,
        ms: Math.round(performance.now() - started),
        error: { name: "NoAudio", message: "Response had no inline audio part" },
      };
    }
    const bytes = base64ToBytes(inline.data);
    const rate = Number(/rate=(\d+)/.exec(inline.mimeType)?.[1] ?? 24000);
    player.src = URL.createObjectURL(inline.mimeType.startsWith("audio/L16") ? pcmToWav(bytes, rate) : new Blob([bytes as BlobPart], { type: inline.mimeType }));
    player.hidden = false;
    (window as unknown as { checkAudioBase64?: string }).checkAudioBase64 = inline.data;
    return {
      model: modelName,
      ok: true,
      ms: Math.round(performance.now() - started),
      mimeType: inline.mimeType,
      audioBytes: bytes.length,
    };
  } catch (e) {
    return { model: modelName, ok: false, ms: Math.round(performance.now() - started), error: describeError(e) };
  }
}

function looksLikeBillingOrQuota(r: CallResult): boolean {
  const e = r.error;
  if (!e) return false;
  const blob = `${e.httpStatus ?? ""} ${e.message} ${JSON.stringify(e.details ?? "")}`.toLowerCase();
  return e.httpStatus === 429 || /billing|quota|resource_exhausted|free tier|paid/.test(blob);
}

async function run() {
  const report: Record<string, unknown> = { startedAt: new Date().toISOString(), sentence: SENTENCE };
  show({ status: "running" });
  report.textControl = await textCall(params.get("text") ?? TEXT_MODEL);
  show(report);
  if (params.get("speech") === "0") {
    report.finishedAt = new Date().toISOString();
    show(report);
    (window as unknown as { checkResult?: unknown }).checkResult = report;
    return;
  }
  const speechModel = params.get("model") ?? SPEECH_MODEL;
  const primary = await speechCall(speechModel);
  report.speech = primary;
  if (!primary.ok && looksLikeBillingOrQuota(primary) && params.get("lite") !== "0") {
    report.speechLite = await speechCall(SPEECH_MODEL_LITE);
  }
  report.finishedAt = new Date().toISOString();
  show(report);
  (window as unknown as { checkResult?: unknown }).checkResult = report;
}

document.querySelector<HTMLButtonElement>("#run")!.addEventListener("click", run);
