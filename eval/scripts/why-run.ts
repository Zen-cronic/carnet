// Runs "Why?" on every card of each sentence, one app launch per sentence, on a Simulator or an iPhone,
// and writes one JSON file in the shape eval/scripts/score-why.ts reads.
// Each launch: `-demoText <sentence> -autoCheck -autoWhy all` (Debug build). The app checks the sentence as
// it always does, explains each card in turn, and prints WHY_CHECK / WHY_RESULT / WHY_DONE lines.
//
// Usage: node eval/scripts/why-run.ts --set <name> (--sim <udid> | --device <id>) [--tools on] [--only id,id]
//          [--shots <prefix>] --out <file.json> [--build "<text>"] [--label "<device text>"]
import { spawn, execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { itemFromConsole, type WhyItem, type WhyRun } from "./why.ts";

const BUNDLE = "com.kaungzinhein.carnet";
const args = process.argv.slice(2);
const flag = (name: string) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const set = flag("--set");
const sim = flag("--sim");
const device = flag("--device");
const tools = flag("--tools") === "on";
const only = flag("--only")?.split(",");
const shots = flag("--shots");
const out = flag("--out");
if (!set || !out || (!sim && !device)) {
  console.error("Usage: node eval/scripts/why-run.ts --set <name> (--sim <udid> | --device <id>) --out <file.json>");
  process.exit(2);
}
const sets = JSON.parse(readFileSync("eval/why/sentences.json", "utf8")).sets as Record<string, { id: string; sentence: string }[]>;
const sentences = (sets[set] ?? []).filter((s) => !only || only.includes(s.id));
if (sentences.length === 0) throw new Error(`no sentences in set ${set}`);

function launch(id: string, sentence: string): Promise<string[]> {
  const appArgs = ["-demoText", sentence, "-autoCheck", "-autoWhy", "all"];
  if (tools) appArgs.push("-whyTools", "on");
  if (shots) appArgs.push("-whyShot", `${shots}-${id}`, "-checkShot", `${shots}-${id}-check`);
  const cmd = sim
    ? ["simctl", "launch", "--console-pty", "--terminate-running-process", sim, BUNDLE, ...appArgs]
    : ["devicectl", "device", "process", "launch", "--console", "--terminate-existing", "--device", device!, BUNDLE, "--", ...appArgs];
  return new Promise((resolve) => {
    const child = spawn("xcrun", cmd, { stdio: ["ignore", "pipe", "pipe"] });
    const lines: string[] = [];
    let buffer = "";
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      // Leave a moment for the sheet's screenshot, then stop the app.
      setTimeout(() => {
        child.kill("SIGTERM");
        resolve(lines);
      }, shots ? 4000 : 300);
    };
    const timer = setTimeout(() => {
      lines.push("WHY_TIMEOUT");
      finish();
    }, 150_000);
    const onData = (chunk: Buffer) => {
      buffer += chunk.toString("utf8");
      let nl: number;
      while ((nl = buffer.indexOf("\n")) >= 0) {
        const line = buffer.slice(0, nl).replace(/\r$/, "");
        buffer = buffer.slice(nl + 1);
        if (line.includes("WHY_")) lines.push(line);
        if (line.includes("WHY_DONE")) finish();
      }
    };
    child.stdout.on("data", onData);
    child.stderr.on("data", onData);
    child.on("exit", () => finish());
  });
}

const items: WhyItem[] = [];
for (const s of sentences) {
  const started = Date.now();
  const lines = await launch(s.id, s.sentence);
  const item = itemFromConsole(s.id, s.sentence, lines);
  if (lines.includes("WHY_TIMEOUT")) item.checkFailed = "timeout (no WHY_DONE within 150 s)";
  else if (!item.check) item.checkFailed = "no WHY_CHECK line (the check failed or did not finish)";
  items.push(item);
  const overrides = item.whys.flatMap((w) => (w.shownFacts ?? []).filter((f) => f.status === "corrected").map((f) => f.text));
  console.log(`${s.id} ${((Date.now() - started) / 1000).toFixed(0)} s, cards ${item.whys.length}${overrides.length ? `, OVERRIDE: ${overrides.join("; ")}` : ""}${item.checkFailed ? `, ${item.checkFailed}` : ""}`);
}
if (sim) {
  try {
    execFileSync("xcrun", ["simctl", "terminate", sim, BUNDLE], { stdio: "ignore" });
  } catch {}
}
const run: WhyRun = {
  build: flag("--build"),
  device: flag("--label") ?? (sim ? `iOS Simulator ${sim}` : `device ${device}`),
  date: new Date().toISOString(),
  why: tools ? "dictionary tools on (-whyTools on, Debug only)" : "no tools (the app's default)",
  items,
};
writeFileSync(out, JSON.stringify({ set, route: "on-device only (Apple Foundation Models through Firebase AI Logic), greedy", check: "no tools + dictionary checker (app default)", ...run }, null, 2) + "\n");
console.log(`Wrote ${out}`);
