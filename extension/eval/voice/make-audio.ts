// Makes the voice test's audio on this Mac with the system voices (`say`) and ffmpeg. Nothing is
// downloaded or uploaded. Usage: node eval/voice/make-audio.ts [--set supplementary]
// Out: eval/voice/out/audio/<clip>.wav (16 kHz mono) and .webm (Opus, as Chrome's MediaRecorder makes),
// plus eval/voice/out/manifest.json. Every clip has half a second of quiet before the speech and most of a
// second after, like pressing Speak, talking, then pressing Stop.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync, existsSync, rmSync } from "node:fs";
import { resolve } from "node:path";

const here = import.meta.dirname;
const out = resolve(here, "out", "audio");
mkdirSync(out, { recursive: true });
const { sentences } = JSON.parse(readFileSync(resolve(here, "sentences.json"), "utf8")) as { sentences: { id: string; text: string }[] };

/** Conditions and the voices used for each. Clean: four voices. Degraded: other voices, so the two sets
 * don't share a voice and a sentence. */
export const CONDITIONS = [
  { condition: "clean", voices: ["Thomas", "Jacques", "Flo (French (France))", "Amélie"] },
  // Light room noise (pink noise about 25 dB under the speech) and a short room echo.
  { condition: "noise", voices: ["Eddy (French (France))", "Sandy (French (France))"] },
  // A low-bitrate round trip (Opus at 12 kbit/s), like a poor headset or a busy computer.
  { condition: "lowbit", voices: ["Shelley (French (France))", "Rocko (French (France))"] },
] as const;

/** Added after the first runs (README, "Supplementary set"): the two natural-sounding voices, Thomas and
 * Amélie, with the same noise and low bitrate. The voices above other than these two are formant voices,
 * which sound robotic. */
export const SUPPLEMENTARY = [
  { condition: "noise", voices: ["Thomas", "Amélie"] },
  { condition: "lowbit", voices: ["Thomas", "Amélie"] },
] as const;
const supplementary = process.argv.includes("--set") && process.argv[process.argv.indexOf("--set") + 1] === "supplementary";

const slug = (v: string) => v.replace(/\s*\(French \((France|Canada)\)\)/, "").toLowerCase().normalize("NFD").replace(/[^a-z]/g, "");
const ff = (...args: string[]) => execFileSync("ffmpeg", ["-hide_banner", "-loglevel", "error", "-y", ...args]);
const pad = "adelay=500|500,apad=pad_dur=0.8";

const manifest: { clip: string; sentence: string; voice: string; condition: string; wav: string; webm: string; seconds: number }[] = [];
for (const { condition, voices } of supplementary ? SUPPLEMENTARY : CONDITIONS) {
  for (const voice of voices) {
    for (const s of sentences) {
      const clip = `${condition}-${slug(voice)}-${s.id}`;
      const aiff = resolve(out, `${clip}.aiff`);
      const wav = resolve(out, `${clip}.wav`);
      const webm = resolve(out, `${clip}.webm`);
      if (!existsSync(wav) || !existsSync(webm)) {
        execFileSync("say", ["-v", voice, "-o", aiff, s.text]);
        if (condition === "clean") {
          ff("-i", aiff, "-af", pad, "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav);
        } else if (condition === "noise") {
          ff("-i", aiff, "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.02:seed=7:sample_rate=22050",
            "-filter_complex", `[0:a]${pad},aecho=0.8:0.6:35:0.2[s];[s][1:a]amix=inputs=2:duration=first:normalize=0`,
            "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav);
        } else {
          const tmp = resolve(out, `${clip}.lowbit.ogg`);
          ff("-i", aiff, "-af", pad, "-ac", "1", "-ar", "16000", "-c:a", "libopus", "-b:a", "12k", tmp);
          ff("-i", tmp, "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav);
          rmSync(tmp);
        }
        // What the side panel's recorder hands over: Opus in WebM at 48 kHz.
        ff("-i", wav, "-ac", "1", "-ar", "48000", "-c:a", "libopus", "-b:a", "32k", webm);
        rmSync(aiff);
      }
      const seconds = Number(execFileSync("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", wav]).toString().trim());
      manifest.push({ clip, sentence: s.id, voice, condition, wav: `audio/${clip}.wav`, webm: `audio/${clip}.webm`, seconds });
    }
  }
}
writeFileSync(resolve(here, "out", supplementary ? "manifest-supplementary.json" : "manifest.json"), JSON.stringify(manifest, null, 1));
console.log(`${manifest.length} clips in ${out}`);
