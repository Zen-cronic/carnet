// Runs one check page in a real browser and saves its result as JSON.
//
// Usage: node checks/run-check.mjs <tts|ondevice> [--chrome] [--headed]
//          [--user-data-dir <dir>] [--chrome-arg <flag>]... [--query <a=b&c=d>]
//          [--audio-out <file.wav>] [--label <name>]
//
// --chrome uses the installed Google Chrome instead of Playwright's Chromium.
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";
import { createServer } from "vite";

const here = dirname(fileURLToPath(import.meta.url));
const webRoot = resolve(here, "..");

const args = process.argv.slice(2);
const check = args[0];
if (!["tts", "ondevice"].includes(check)) {
  console.error("Usage: node checks/run-check.mjs <tts|ondevice> [options]");
  process.exit(2);
}
const flag = (name) => args.includes(name);
const values = (name) => args.flatMap((a, i) => (a === name && args[i + 1] ? [args[i + 1]] : []));
const value = (name) => values(name)[0];

// Values that must never end up in a saved result.
function secrets() {
  const found = [];
  const env = join(webRoot, ".env.local");
  if (existsSync(env)) {
    for (const m of readFileSync(env, "utf8").matchAll(/^\s*VITE_[A-Z_]+\s*=\s*(.+)\s*$/gm)) found.push(m[1].trim());
  }
  const config = join(webRoot, "src/firebase-config.local.ts");
  if (existsSync(config)) {
    const m = /apiKey:\s*"([^"]+)"/.exec(readFileSync(config, "utf8"));
    if (m) found.push(m[1]);
  }
  return found.filter((s) => s.length > 8);
}
const redact = (text) => secrets().reduce((t, s) => t.split(s).join("<redacted>"), text);

const server = await createServer({ root: webRoot, configFile: join(webRoot, "vite.config.ts"), logLevel: "error" });
await server.listen();
const port = server.config.server.port;
const query = value("--query");
const url = `http://localhost:${port}/checks/${check}.html${query ? `?${query}` : ""}`;

const launchOptions = {
  headless: !flag("--headed"),
  channel: flag("--chrome") ? "chrome" : undefined,
  args: values("--chrome-arg"),
};
const userDataDir = value("--user-data-dir");
const context = userDataDir
  ? await chromium.launchPersistentContext(userDataDir, launchOptions)
  : await (await chromium.launch(launchOptions)).newContext();

const consoleLines = [];
const page = context.pages()[0] ?? (await context.newPage());
page.on("console", (m) => consoleLines.push(`${m.type()}: ${m.text()}`));
page.on("pageerror", (e) => consoleLines.push(`pageerror: ${e.message}`));

let result;
try {
  await page.goto(url);
  await page.click("#run");
  await page.waitForFunction(() => window.checkResult, null, { timeout: 180_000 });
  result = await page.evaluate(() => window.checkResult);
  const audioOut = value("--audio-out");
  if (audioOut && check === "tts") {
    const b64 = await page.evaluate(() => window.checkAudioBase64);
    if (b64) writeFileSync(audioOut, Buffer.from(b64, "base64"));
  }
} catch (e) {
  result = { runnerError: String(e?.message ?? e) };
} finally {
  await context.close();
  await server.close();
}

result.browser = flag("--chrome") ? "Google Chrome" : "Playwright Chromium";
result.headless = !flag("--headed");
result.chromeArgs = values("--chrome-arg");
result.console = consoleLines.slice(-40);

const text = redact(JSON.stringify(result, null, 2));
const resultsDir = join(here, "results");
mkdirSync(resultsDir, { recursive: true });
const label = value("--label") ?? (flag("--chrome") ? "chrome" : "chromium");
const file = join(resultsDir, `${check}-${label}.json`);
writeFileSync(file, `${text}\n`);
console.log(text);
console.log(`Saved ${file}`);
process.exit(0);
