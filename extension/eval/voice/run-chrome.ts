// Runs the voice test in installed Chrome, on this computer only.
// Chrome starts with a copy of a profile that already holds its on-device model (set CARNET_CHROME_PROFILE),
// loads a fresh copy of the built extension (dist/), and transcribes each clip from an extension page, the
// same place the side panel runs. Chrome's internet is cut off for the whole run (every request goes to a
// proxy that doesn't exist; only 127.0.0.1, where the clips are served, is reachable), so an option that
// works here works without the network.
// Usage: CARNET_CHROME_PROFILE=<dir> node eval/voice/run-chrome.ts [--set supplementary] [--conditions clean,noise] [--clips a,b] [--limit N] <option> [<option> …]
// Options are in OPTIONS below. Out: eval/voice/runs/<option>.jsonl, one line per clip (see score.ts).
import { spawn, execFileSync } from "node:child_process";
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync, appendFileSync, existsSync } from "node:fs";
import { createServer } from "node:http";
import { resolve, extname } from "node:path";
import { tmpdir } from "node:os";
import { agreement } from "../../src/chat/words.ts";
import { AUDIO_OPTIONS, TRANSCRIBE_PROMPT, recognizeLocally, joinResults, endSentence, cleanTranscript } from "../../src/chat/voice.ts";

/** For the lm-strict options: a session that only transcribes, French audio in and the French words out. */
const STRICT_OPTIONS = {
  expectedInputs: [{ type: "text", languages: ["en"] }, { type: "audio", languages: ["fr"] }],
  expectedOutputs: [{ type: "text", languages: ["fr"] }],
};
const STRICT_PROMPT = "You are a transcription tool. The user sends a recording of one person speaking French. Write down exactly the words that were said, in French, with normal punctuation. Keep every mistake the speaker makes: never correct grammar, gender or verb forms. Do not translate, answer, explain or add anything. Reply with the transcript only.";

const here = import.meta.dirname;
const CHROME = process.env.CHROME_BIN ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = Number(process.env.CDP_PORT ?? 47291);
const args = process.argv.slice(2);
const flag = (name: string) => { const i = args.indexOf(name); if (i < 0) return undefined; const v = args[i + 1]; args.splice(i, 2); return v; };
const conditions = flag("--conditions")?.split(",");
const only = flag("--clips")?.split(",");
const set = flag("--set") ?? "main";
const limit = Number(flag("--limit") ?? Infinity);
const options = args;
/** Two transcripts that agree on less than this share of words are flagged as unclear. */
const AGREE = Number(process.env.AGREE ?? 0.8);
const profileSrc = process.env.CARNET_CHROME_PROFILE;
if (!profileSrc || !options.length) {
  console.error("Usage: CARNET_CHROME_PROFILE=<profile dir with Chrome's on-device model> node eval/voice/run-chrome.ts [--conditions clean] [--limit N] <option> …");
  process.exit(2);
}

type Clip = { clip: string; sentence: string; voice: string; condition: string; wav: string; webm: string; seconds: number };
const manifest = (JSON.parse(readFileSync(resolve(here, "out", set === "main" ? "manifest.json" : `manifest-${set}.json`), "utf8")) as Clip[])
  .filter((c) => (!conditions || conditions.includes(c.condition)) && (!only || only.includes(c.clip)));

// The page side: every option takes a clip's URLs and returns { heard, ms } or { error }.
// ms runs from the moment the speech has ended (Stop pressed, recording in hand) to the transcript.
const PAGE = String.raw`
// The extension's own code for the sr-product option, as it ships (src/chat/voice.ts).
const sr = () => globalThis.SpeechRecognition ?? globalThis.webkitSpeechRecognition;
${[cleanTranscript, joinResults, endSentence, recognizeLocally].map(String).join("\n")}
const OPT = ${JSON.stringify({ AUDIO_OPTIONS, TRANSCRIBE_PROMPT, STRICT_PROMPT, STRICT_OPTIONS })};
const get = async (url) => (await fetch(url)).arrayBuffer();
const clean = (t) => t.replace(/^\s*(?:transcription|transcript)\s*:\s*/i, "").replace(/^["«»\s]+|["«»\s]+$/g, "").replace(/\s+/g, " ").trim();
async function decode(ab, rate) {
  const ctx = rate ? new AudioContext({ sampleRate: rate }) : new AudioContext();
  try { return await ctx.decodeAudioData(ab.slice(0)); } finally { ctx.close(); }
}
// Mono 16 kHz, with the quiet before and after the speech cut to 150 ms.
async function prep(ab) {
  const b = await decode(ab);
  const d = b.getChannelData(0);
  let first = 0, last = d.length - 1;
  while (first < d.length && Math.abs(d[first]) < 0.02) first++;
  while (last > first && Math.abs(d[last]) < 0.02) last--;
  const margin = Math.round(0.15 * b.sampleRate);
  const from = Math.max(0, first - margin), to = Math.min(d.length, last + margin);
  const seconds = (to - from) / b.sampleRate;
  const off = new OfflineAudioContext(1, Math.ceil(seconds * 16000), 16000);
  const src = off.createBufferSource();
  const cut = new AudioBuffer({ length: to - from, numberOfChannels: 1, sampleRate: b.sampleRate });
  cut.copyToChannel(d.subarray(from, to), 0);
  src.buffer = cut; src.connect(off.destination); src.start();
  return off.startRendering();
}
const strictSession = (extra = {}) => LanguageModel.create({ ...OPT.STRICT_OPTIONS, initialPrompts: [{ role: "system", content: OPT.STRICT_PROMPT }], ...extra });
const audioOnly = (value) => [{ role: "user", content: [{ type: "audio", value }] }];
let base = null;
const few = {};
const OPTIONS = {
  // What the extension shipped with: a WebM recording decoded to an AudioBuffer, the short instruction after it.
  "lm-shipped": async (c) => { const ab = await get(c.webm); const t0 = performance.now(); const s = await LanguageModel.create(OPT.AUDIO_OPTIONS); try { const audio = await decode(ab); return { heard: clean(await s.prompt([{ role: "user", content: [{ type: "audio", value: audio }, { type: "text", value: OPT.TRANSCRIBE_PROMPT }] }])), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // A transcription-only system prompt, French audio declared, the audio alone in the turn.
  "lm-strict": async (c) => { const ab = await get(c.webm); const t0 = performance.now(); const s = await strictSession(); try { return { heard: clean(await s.prompt(audioOnly(await decode(ab)))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // The same, with 16 kHz mono audio and the quiet trimmed.
  "lm-strict-16k": async (c) => { const ab = await get(c.webm); const t0 = performance.now(); const s = await strictSession(); try { return { heard: clean(await s.prompt(audioOnly(await prep(ab)))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // The same, with the WebM recording passed as a Blob.
  "lm-strict-blob": async (c) => { const ab = await get(c.webm); const t0 = performance.now(); const s = await strictSession(); try { return { heard: clean(await s.prompt(audioOnly(new Blob([ab], { type: "audio/webm" })))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // The same, with a 16 kHz WAV file as a Blob.
  "lm-strict-wav": async (c) => { const ab = await get(c.wav); const t0 = performance.now(); const s = await strictSession(); try { return { heard: clean(await s.prompt(audioOnly(new Blob([ab], { type: "audio/wav" })))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // The same, asking for low randomness (Chrome may ignore or refuse it).
  "lm-strict-cold": async (c) => { const ab = await get(c.webm); const t0 = performance.now(); const s = await strictSession({ temperature: 0.1, topK: 1 }); try { return { heard: clean(await s.prompt(audioOnly(await prep(ab)))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // One session made ahead of time; a clone of it per recording.
  "lm-clone": async (c) => { base ??= await strictSession(); const ab = await get(c.webm); const t0 = performance.now(); const s = await base.clone(); try { return { heard: clean(await s.prompt(audioOnly(await prep(ab)))), ms: performance.now() - t0 }; } finally { s.destroy(); } },
  // Two worked examples (other sentences, other voice) before the recording.
  "lm-fewshot": async (c) => {
    if (!few.ex) few.ex = await Promise.all(["fewshot-1", "fewshot-2"].map(async (n) => prep(await get(c.origin + "/audio/" + n + ".webm"))));
    const ab = await get(c.webm); const t0 = performance.now();
    const s = await LanguageModel.create({ ...OPT.STRICT_OPTIONS, initialPrompts: [{ role: "system", content: OPT.STRICT_PROMPT },
      ...audioOnly(few.ex[0]), { role: "assistant", content: "Je prends le métro pour aller au travail." },
      ...audioOnly(few.ex[1]), { role: "assistant", content: "Hier, je suis allé au parc avec mon amis." }] });
    try { return { heard: clean(await s.prompt(audioOnly(await prep(ab)))), ms: performance.now() - t0 }; } finally { s.destroy(); }
  },
  // Two transcriptions of the same recording; low agreement flags the transcript as unclear.
  "lm-vote": async (c) => {
    const ab = await get(c.wav); const t0 = performance.now();
    const once = async () => { const s = await strictSession(); try { return clean(await s.prompt(audioOnly(new Blob([ab], { type: "audio/wav" })))); } finally { s.destroy(); } };
    const [a, b] = await Promise.all([once(), once()]);
    return { heard: a, second: b, ms: performance.now() - t0 };
  },
  // Chrome's speech recognition with processLocally: the clip is played into it as a live microphone
  // track would be, then stopped when the clip ends (Stop pressed).
  "sr-local": (c) => srRun(c, {}),
  // The extension's recognizeLocally, as the side panel calls it: listening to a microphone track, Stop
  // pressed when the clip ends, the transcript as it lands in the message box.
  "sr-product": async (c) => {
    const ab = await get(c.wav);
    const ctx = new AudioContext();
    const buf = await ctx.decodeAudioData(ab.slice(0));
    const dest = ctx.createMediaStreamDestination();
    const src = ctx.createBufferSource(); src.buffer = buf; src.connect(dest);
    const r = recognizeLocally(dest.stream.getAudioTracks()[0]);
    await new Promise((res) => setTimeout(res, 300));
    src.start();
    await new Promise((res) => { src.onended = res; });
    const tEnd = performance.now();
    r.stop();
    const heard = await Promise.race([r.result, new Promise((_, no) => setTimeout(() => no(new Error("no end after 20 s")), 20000))]);
    const ms = performance.now() - tEnd;
    ctx.close();
    return { heard, ms };
  },
  "sr-local-interim": (c) => srRun(c, { interim: true }),
  // After the clip ends, keep listening until Chrome has been quiet for 800 ms (at most 4 s), then stop; the
  // text is every result Chrome holds at the end, final or not.
  "sr-local-tail": (c) => srRun(c, { interim: true, tail: true }),
  "sr-events": (c) => srRun(c, { interim: true, tail: true, log: true }),
  // The same as sr-local-tail, with the clip played at 16 kHz.
  "sr-16k": (c) => srRun(c, { interim: true, tail: true, rate: 16000 }),
  // The same as sr-local-tail, one utterance (Chrome ends it at the first long pause).
  "sr-single": (c) => srRun(c, { interim: true, tail: true, single: true }),
  // The same as sr-local-tail, with quality set for dictation or for conversation (the default is "command").
  "sr-dictation": (c) => srRun(c, { interim: true, tail: true, quality: "dictation" }),
  "sr-conversation": (c) => srRun(c, { interim: true, tail: true, quality: "conversation" }),
  // Diagnostics: only the first 2.1 s of the clip, or from 2.1 s on.
  "sr-head": (c) => srRun(c, { interim: true, tail: true, crop: [0, 2.1] }),
  "sr-rest": (c) => srRun(c, { interim: true, tail: true, crop: [1.9, 99] }),
  // The same as sr-local-tail, 10 dB quieter; and with a faint noise floor added (no digital silence).
  "sr-gain": (c) => srRun(c, { interim: true, tail: true, gain: 0.3 }),
  "sr-dither": (c) => srRun(c, { interim: true, tail: true, dither: 0.003 }),
  // The same as sr-local-tail, with two seconds between the recogniser starting and the speech.
  "sr-warm": (c) => srRun(c, { interim: true, tail: true, warm: 2000 }),
  "sr-packs": async () => { const out = {}; for (const quality of ["command", "dictation", "conversation"]) { const o = { langs: ["fr-FR"], processLocally: true, quality }; try { const a = await SpeechRecognition.available(o); let inst = null; if (a === "downloadable") inst = await SpeechRecognition.install(o).catch((e) => "install: " + e.message); out[quality] = [a, inst, await SpeechRecognition.available(o)]; } catch (e) { out[quality] = "throws " + e.message; } } return { heard: JSON.stringify(out), ms: 0 }; },
  "sr-quality": async () => { const r = new SpeechRecognition(); const before = r.quality; const tried = {}; for (const q of ["command", "dictation", "conversation", "high", "low", "x"]) { try { r.quality = q; tried[q] = r.quality; } catch (e) { tried[q] = "throws " + e.message; } } return { heard: JSON.stringify({ before, tried, phrases: String(r.phrases), unspoken: r.unspokenPunctuation }), ms: 0 }; },
};
async function srRun(c, o) {
  const ab = await get(c.wav);
  const ctx = o.rate ? new AudioContext({ sampleRate: o.rate }) : new AudioContext();
  const buf = await ctx.decodeAudioData(ab.slice(0));
  const dest = ctx.createMediaStreamDestination();
  if (o.dither) { for (let ch = 0; ch < buf.numberOfChannels; ch++) { const d = buf.getChannelData(ch); for (let i = 0; i < d.length; i++) d[i] += (Math.random() * 2 - 1) * o.dither; } }
  let play = buf;
  if (o.crop) { const [a, b] = o.crop.map((x) => Math.min(buf.length, Math.round(x * buf.sampleRate))); play = new AudioBuffer({ length: b - a, numberOfChannels: 1, sampleRate: buf.sampleRate }); play.copyToChannel(buf.getChannelData(0).subarray(a, b), 0); }
  const src = ctx.createBufferSource(); src.buffer = play;
  if (o.gain) { const g = ctx.createGain(); g.gain.value = o.gain; src.connect(g); g.connect(dest); } else src.connect(dest);
  const SR = globalThis.SpeechRecognition ?? globalThis.webkitSpeechRecognition;
  const r = new SR();
  r.lang = "fr-FR"; r.processLocally = true; r.continuous = !o.single; r.interimResults = !!o.interim; r.maxAlternatives = 1;
  if (o.quality) r.quality = o.quality;
  let text = [], conf = [], interim = "", tEnd = 0, err = null, snapshot = [], lastEvent = 0;
  const log = [];
  const t0 = performance.now();
  const done = new Promise((res) => {
    r.onresult = (e) => {
      lastEvent = performance.now();
      snapshot = Array.from(e.results, (x) => ({ t: x[0].transcript, f: x.isFinal, c: x[0].confidence }));
      if (o.log) log.push({ at: Math.round(lastEvent - t0), i: e.resultIndex, r: snapshot.map((x) => (x.f ? "F:" : "i:") + x.t) });
      if (o.tail) return;
      interim = ""; for (let i = e.resultIndex; i < e.results.length; i++) { if (e.results[i].isFinal) { text.push(e.results[i][0].transcript); conf.push(e.results[i][0].confidence); } else interim += e.results[i][0].transcript; } };
    r.onerror = (e) => { err = e.error + (e.message ? ": " + e.message : ""); };
    r.onend = () => res();
  });
  const started = new Promise((res) => { r.onaudiostart = res; setTimeout(res, 3000); });
  r.start(dest.stream.getAudioTracks()[0]);
  await started;
  if (o.warm) await new Promise((res) => setTimeout(res, o.warm));
  src.start();
  await new Promise((res) => { src.onended = res; });
  tEnd = performance.now();
  if (o.log) log.push({ at: Math.round(tEnd - t0), audioEnded: true });
  if (o.tail) { lastEvent = Math.max(lastEvent, tEnd); while (performance.now() - lastEvent < 800 && performance.now() - tEnd < 4000) await new Promise((res) => setTimeout(res, 50)); }
  r.stop();
  await Promise.race([done, new Promise((res) => setTimeout(res, 20000))]);
  const ms = performance.now() - tEnd;
  ctx.close();
  if (o.tail) { text = snapshot.map((x) => x.t); conf = snapshot.filter((x) => x.f).map((x) => x.c); }
  if (o.log) return { heard: JSON.stringify({ text: text.join(" "), err, log }), ms };
  if (err && err !== "no-speech" && !text.length) return { error: err };
  return { heard: clean(text.join(" ") || interim), ms, confidence: conf.length ? Math.min(...conf) : null };
}
globalThis.__voice = async (name, c) => { try { return await OPTIONS[name](c); } catch (e) { return { error: (e && e.name ? e.name + ": " : "") + (e && e.message || String(e)) }; } };
"ready";
`;

// Serve the clips to the extension page from 127.0.0.1.
const types: Record<string, string> = { ".wav": "audio/wav", ".webm": "audio/webm", ".json": "application/json" };
const server = createServer((req, res) => {
  const p = resolve(here, "out", "." + decodeURIComponent(new URL(req.url ?? "/", "http://x").pathname));
  res.setHeader("access-control-allow-origin", "*");
  if (!p.startsWith(resolve(here, "out")) || !existsSync(p)) { res.statusCode = 404; res.end(); return; }
  res.setHeader("content-type", types[extname(p)] ?? "application/octet-stream");
  res.end(readFileSync(p));
});
await new Promise<void>((ok) => server.listen(0, "127.0.0.1", ok));
const origin = `http://127.0.0.1:${(server.address() as { port: number }).port}`;

// Two worked examples for lm-fewshot, not in the test set.
for (const [n, text] of [["fewshot-1", "Je prends le métro pour aller au travail."], ["fewshot-2", "Hier, je suis allé au parc avec mon amis."]]) {
  const webm = resolve(here, "out", "audio", `${n}.webm`);
  if (!existsSync(webm)) {
    const aiff = resolve(here, "out", "audio", `${n}.aiff`);
    execFileSync("say", ["-v", "Grandpa (French (France))", "-o", aiff, text]);
    execFileSync("ffmpeg", ["-hide_banner", "-loglevel", "error", "-y", "-i", aiff, "-af", "adelay=500|500,apad=pad_dur=0.8", "-ac", "1", "-ar", "48000", "-c:a", "libopus", "-b:a", "32k", webm]);
    rmSync(aiff);
  }
}

// A throwaway copy of the profile (APFS clone) and of the extension.
const stamp = new Date().toISOString().replace(/[:.]/g, "-");
const work = resolve(tmpdir(), `carnet-voice-${stamp}`);
mkdirSync(work, { recursive: true });
const profile = resolve(work, "profile");
const ext = resolve(work, "ext");
execFileSync("cp", ["-cR", profileSrc, profile]);
cpSync(resolve(here, "..", "..", "dist"), ext, { recursive: true });

const proc = spawn(CHROME, [
  `--user-data-dir=${profile}`, `--remote-debugging-port=${PORT}`, "--enable-unsafe-extension-debugging",
  "--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required",
  // No internet: every request goes to a proxy that isn't there. Chrome never proxies 127.0.0.1.
  "--proxy-server=http://127.0.0.1:9", "about:blank",
], { stdio: "ignore" });
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
let ver: { webSocketDebuggerUrl: string } | undefined;
for (let i = 0; i < 60 && !ver; i++) { try { ver = await (await fetch(`http://127.0.0.1:${PORT}/json/version`)).json() as typeof ver; } catch { await sleep(500); } }
if (!ver) throw new Error("Chrome did not start");
const ws = new WebSocket(ver.webSocketDebuggerUrl);
await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = no; });
let nextId = 0;
const pending = new Map<number, (m: any) => void>();
const attached: { sessionId: string; url: string; targetId: string }[] = [];
ws.onmessage = (ev) => {
  const m = JSON.parse(String(ev.data));
  if (m.id && pending.has(m.id)) { pending.get(m.id)!(m); pending.delete(m.id); }
  if (m.method === "Target.attachedToTarget") attached.push({ sessionId: m.params.sessionId, url: m.params.targetInfo.url, targetId: m.params.targetInfo.targetId });
};
const send = (method: string, params: object = {}, sessionId?: string) => new Promise<any>((ok, no) => {
  const id = ++nextId;
  pending.set(id, (m) => (m.error ? no(new Error(m.error.message)) : ok(m.result)));
  ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
});
const evaluate = async (sessionId: string, expression: string, userGesture = false) => {
  const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture }, sessionId);
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
  return r.result.value;
};

// A run on some of the clips (--clips, --limit) is a diagnostic and goes in runs/diagnostics/, out of the tables.
const runs = resolve(here, "runs", only || Number.isFinite(limit) ? "diagnostics" : set === "main" ? "." : set);
mkdirSync(runs, { recursive: true });
try {
  await send("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: false, flatten: true });
  const { id } = await send("Extensions.loadUnpacked", { path: ext });
  const { targetId } = await send("Target.createTarget", { url: `chrome-extension://${id}/mic.html` });
  let page: string | undefined;
  for (let i = 0; i < 100 && !page; i++) { page = attached.find((a) => a.targetId === targetId)?.sessionId; if (!page) { await send("Target.attachToTarget", { targetId, flatten: true }).catch(() => {}); await sleep(200); } }
  if (!page) throw new Error("extension page not attached");
  await sleep(1500);
  const env = await evaluate(page, `(async () => {
    const SR = globalThis.SpeechRecognition;
    const o = { langs: ["fr-FR"], processLocally: true };
    const before = SR?.available ? await SR.available(o) : "no API";
    let installed = null;
    if (before === "downloadable" || before === "downloading") installed = await SR.install(o).catch((e) => "install failed: " + e.message);
    return { chrome: navigator.userAgent.match(/Chrome\\/([\\d.]+)/)?.[1], speechBefore: before, installed, speechAfter: SR?.available ? await SR.available(o) : "no API",
      modelAudio: await LanguageModel.availability(${JSON.stringify(STRICT_OPTIONS)}).catch((e) => "error: " + e.message),
      internet: await fetch("https://www.google.com/generate_204", { cache: "no-store" }).then((r) => "reachable " + r.status, () => "cut off") };
  })()`, true);
  console.log("environment", JSON.stringify(env));
  if (runs.endsWith("runs")) writeFileSync(resolve(runs, "environment.json"), JSON.stringify({ at: new Date().toISOString(), ...env }, null, 1));
  if (!String(env.internet).startsWith("cut off")) throw new Error("the internet is reachable from Chrome; refusing to run");
  console.log(await evaluate(page, PAGE));
  for (const option of options) {
    const file = resolve(runs, `${option}.jsonl`);
    writeFileSync(file, "");
    const t0 = Date.now();
    for (const c of manifest.slice(0, limit)) {
      const r = await evaluate(page, `__voice(${JSON.stringify(option)}, ${JSON.stringify({ origin, webm: `${origin}/${c.webm}`, wav: `${origin}/${c.wav}` })})`, true);
      const line = { option, clip: c.clip, sentence: c.sentence, voice: c.voice, condition: c.condition, heard: r.heard ?? "", ms: Math.round(r.ms ?? 0), ...(r.error ? { error: r.error } : {}),
        ...(r.second !== undefined ? { second: r.second, agreement: agreement(r.heard ?? "", r.second), flagged: agreement(r.heard ?? "", r.second) < AGREE } : {}),
        ...(r.confidence !== undefined ? { confidence: r.confidence } : {}) };
      appendFileSync(file, JSON.stringify(line) + "\n");
      console.log(option, c.clip, line.ms, r.error ?? line.heard);
    }
    console.log(`${option}: ${Math.round((Date.now() - t0) / 1000)} s`);
  }
} finally {
  ws.close();
  proc.kill();
  server.close();
  await sleep(2000);
  rmSync(work, { recursive: true, force: true });
}
process.exit(0);
