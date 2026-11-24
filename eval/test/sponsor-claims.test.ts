// Checks the README's "Built with Firebase" table against the code: every file a row cites exists and
// at least one of them imports that row's Firebase module, every Gemini model the README names is called
// somewhere in the app, and every Remote Config key the README names is in the published template and
// in the app's own defaults. If the table and the code stop agreeing, this test fails. See FACTS.md.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const readme = readFileSync("README.md", "utf8");

/** The rows of the table under the "## Built with Firebase" heading, as cells. */
export function builtWithRows(markdown: string): string[][] {
  const start = markdown.indexOf("## Built with Firebase");
  assert.ok(start >= 0, "the README has a Built with Firebase section");
  const lines = markdown.slice(start).split("\n").slice(1);
  const rows: string[][] = [];
  for (const line of lines) {
    if (line.startsWith("## ")) break;
    if (!line.startsWith("|")) {
      if (rows.length > 0) break;
      continue;
    }
    const cells = line.split("|").slice(1, -1).map((c) => c.trim());
    if (cells[0] === "Tag" || /^-+$/.test(cells[0])) continue;
    rows.push(cells);
  }
  return rows;
}

/** The Firebase module a row's tag stands for. */
export function moduleFor(tag: string): string {
  if (tag.startsWith("gemini") || tag === "firebase-ai-logic") return "FirebaseAILogic";
  const modules: Record<string, string> = {
    "cloud-firestore": "FirebaseFirestore",
    "firebase-authentication": "FirebaseAuth",
    "firebase-app-check": "FirebaseAppCheck",
    "firebase-remote-config": "FirebaseRemoteConfig",
    "firebase-performance-monitoring": "FirebasePerformance",
  };
  const m = modules[tag.split(",")[0].trim()];
  assert.ok(m, `no Firebase module is known for the tag "${tag}"`);
  return m;
}

/** The repo paths a cell cites in backticks. */
export function citedPaths(cell: string): string[] {
  return [...cell.matchAll(/`([^`\s]+\.[a-z]+)`/g)].map((m) => m[1]).filter((p) => p.includes("/") || p.endsWith(".json"));
}

function swiftSources(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...swiftSources(p));
    else if (p.endsWith(".swift")) out.push(p);
  }
  return out;
}
const appSource = swiftSources("ios/Carnet").map((p) => readFileSync(p, "utf8")).join("\n");

const rows = builtWithRows(readme);

test("the Built with Firebase table has a row per product the app uses", () => {
  const tags = rows.map((r) => r[0]);
  for (const t of ["firebase-ai-logic", "cloud-firestore", "firebase-authentication", "firebase-app-check", "firebase-remote-config", "firebase-performance-monitoring"]) {
    assert.ok(tags.some((x) => x.split(",").map((s) => s.trim()).includes(t)), `no row for ${t}`);
  }
});

test("every file a row cites exists, and one of them imports the row's Firebase module", () => {
  for (const row of rows) {
    const paths = citedPaths(row[3] ?? "");
    assert.ok(paths.length > 0, `the ${row[0]} row cites no file`);
    for (const p of paths) assert.ok(existsSync(p), `${row[0]}: ${p} is missing`);
    const module = moduleFor(row[0]);
    const swift = paths.filter((p) => p.endsWith(".swift"));
    const imports = (p: string) => readFileSync(p, "utf8").split("\n").some((l) => l.trim() === `import ${module}`);
    assert.ok(swift.some(imports), `${row[0]}: none of ${swift.join(", ")} imports ${module}`);
  }
});

test("every Gemini model the README names is called in the app", () => {
  const models = new Set([...readme.matchAll(/`(gemini-[a-z0-9.\-]+)`/g)].map((m) => m[1]));
  assert.ok(models.size >= 3);
  for (const m of models) assert.ok(appSource.includes(`"${m}"`), `${m} is named in the README but never called in ios/Carnet`);
});

test("every Remote Config key the README names is in the template and in the app", () => {
  const template = JSON.parse(readFileSync("remoteconfig.template.json", "utf8")) as { parameters: Record<string, unknown> };
  const keys = new Set([...readme.matchAll(/Remote Config `([a-z_]+)`/g)].map((m) => m[1]));
  assert.ok(keys.size >= 3);
  for (const k of keys) {
    assert.ok(k in template.parameters, `${k} is named in the README but missing from remoteconfig.template.json`);
    assert.ok(appSource.includes(`"${k}"`), `${k} is named in the README but the app never reads it`);
  }
});

test("negative control: a row citing a missing file or the wrong module fails", () => {
  const fake = builtWithRows("## Built with Firebase\n\n| Tag | P | W | Code | See |\n|---|---|---|---|---|\n| cloud-firestore | x | y | `ios/Carnet/Nope.swift` | z |\n");
  assert.equal(fake.length, 1);
  assert.equal(existsSync(citedPaths(fake[0][3])[0]), false);
  assert.equal(moduleFor("firebase-app-check"), "FirebaseAppCheck");
  assert.throws(() => moduleFor("firebase-hosting"));
  const imports = readFileSync("ios/Carnet/Setup/AITrace.swift", "utf8").includes("import FirebaseFirestore");
  assert.equal(imports, false);
});

test("the README makes no App Check enforcement claim the project doesn't back", () => {
  // On 2026-11-24 the project answered a model request that carried no App Check token, so these lines
  // were false then. Enforcement, once on, is stated in the Security table's own row.
  for (const phrase of ["Firebase AI Logic enforces it", "AI Logic enforcement on", "Only the Carnet app can call the models"]) {
    assert.ok(!readme.includes(phrase), `the README says "${phrase}"`);
  }
});
