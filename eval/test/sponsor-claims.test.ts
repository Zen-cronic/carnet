// Checks the README's "Built with Firebase" table against the code: every file a row cites exists and
// at least one of them imports that row's Firebase module, every Gemini model the README names is one of
// the app's default models, and every Remote Config key the README names is in the repo's template and
// declared by the app. If the table and the code stop agreeing, this test fails. See FACTS.md.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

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

/** One row's checks: it cites a file, every file it cites exists, and one of the cited Swift files
 * imports the row's Firebase module. Throws on the first one that fails. */
export function checkRow(row: string[]): void {
  const paths = citedPaths(row[3] ?? "");
  assert.ok(paths.length > 0, `the ${row[0]} row cites no file`);
  for (const p of paths) assert.ok(existsSync(p), `${row[0]}: ${p} is missing`);
  const module = moduleFor(row[0]);
  const swift = paths.filter((p) => p.endsWith(".swift"));
  const imports = (p: string) => readFileSync(p, "utf8").split("\n").some((l) => l.trim() === `import ${module}`);
  assert.ok(swift.some(imports), `${row[0]}: none of ${swift.join(", ")} imports ${module}`);
  // A TypeScript file cited for Firebase AI Logic (the Chrome extension) must import the Web SDK's firebase/ai.
  for (const p of paths.filter((x) => x.endsWith(".ts"))) {
    if (module === "FirebaseAILogic") assert.ok(/from "firebase\/ai"/.test(readFileSync(p, "utf8")), `${row[0]}: ${p} does not import firebase/ai`);
  }
}

/** Every Gemini model the markdown names in backticks. */
export function namedModels(markdown: string): string[] {
  return [...new Set([...markdown.matchAll(/`(gemini-[a-z0-9.\-]+)`/g)].map((m) => m[1]))];
}

/** The app's default model for each cloud job: each `static let default… = "gemini-…"` declaration in
 * CloudModelConfig.swift. A model named only in a comment or in Debug code is not one of them. */
export function defaultModels(swift: string): Set<string> {
  return new Set([...swift.matchAll(/^\s*static let default\w* = "(gemini-[a-z0-9.\-]+)"/gm)].map((m) => m[1]));
}

/** Throws unless every model is one of the app's default models. */
export function checkModels(models: string[], defaults: Set<string>): void {
  for (const m of models) {
    assert.ok(defaults.has(m), `${m} is named in the README but is not one of the app's default models (CloudModelConfig.swift)`);
  }
}

/** Every Remote Config key the markdown names: each backticked key of a "Remote Config `a`, `b`" list. */
export function namedKeys(markdown: string): string[] {
  const keys = new Set<string>();
  for (const list of markdown.matchAll(/Remote Config ((?:`[a-z][a-z0-9_]*`(?:,? and |, )?)+)/g)) {
    for (const key of list[1].matchAll(/`([a-z][a-z0-9_]*)`/g)) keys.add(key[1]);
  }
  return [...keys];
}

/** The Remote Config keys the app declares: each `static let …Key = "…"` (or `static let key`) declaration. */
export function declaredKeys(swift: string): Set<string> {
  return new Set([...swift.matchAll(/^\s*static let (?:key|\w+Key) = "([a-z][a-z0-9_]*)"/gm)].map((m) => m[1]));
}

/** Throws unless every key is in the template and declared by the app. */
export function checkKeys(keys: string[], template: { parameters: Record<string, unknown> }, declared: Set<string>): void {
  for (const k of keys) {
    assert.ok(k in template.parameters, `${k} is named in the README but missing from remoteconfig.template.json`);
    assert.ok(declared.has(k), `${k} is named in the README but the app never declares it`);
  }
}

const rows = builtWithRows(readme);
const config = readFileSync("ios/Carnet/Setup/CloudModelConfig.swift", "utf8");
const keySource = config + "\n" + readFileSync("ios/Carnet/Setup/AppCheckConfig.swift", "utf8");
const template = JSON.parse(readFileSync("remoteconfig.template.json", "utf8")) as { parameters: Record<string, unknown> };

test("the Built with Firebase table has a row per product the app uses", () => {
  const tags = rows.map((r) => r[0]);
  for (const t of ["firebase-ai-logic", "cloud-firestore", "firebase-authentication", "firebase-app-check", "firebase-remote-config", "firebase-performance-monitoring"]) {
    assert.ok(tags.some((x) => x.split(",").map((s) => s.trim()).includes(t)), `no row for ${t}`);
  }
});

test("every file a row cites exists, and one of them imports the row's Firebase module", () => {
  for (const row of rows) checkRow(row);
});

test("every Gemini model the README names is one of the app's default models", () => {
  const models = namedModels(readme);
  assert.ok(models.length >= 3);
  checkModels(models, defaultModels(config));
});

test("every Remote Config key the README names is in the template and declared by the app", () => {
  const keys = namedKeys(readme);
  assert.ok(keys.length >= 3);
  checkKeys(keys, template, declaredKeys(keySource));
});

test("negative control: the same checks fail on a made-up README", () => {
  const table = (tag: string, code: string) =>
    `## Built with Firebase\n\n| Tag | P | W | Code | See |\n|---|---|---|---|---|\n| ${tag} | x | y | ${code} | z |\n`;
  // A row citing a missing file, a file that doesn't import the row's module, or no file fails.
  assert.throws(() => checkRow(builtWithRows(table("cloud-firestore", "`ios/Carnet/Nope.swift`"))[0]), /Nope\.swift is missing/);
  assert.throws(() => checkRow(builtWithRows(table("cloud-firestore", "`ios/Carnet/Setup/AITrace.swift`"))[0]), /imports FirebaseFirestore/);
  assert.throws(() => checkRow(builtWithRows(table("cloud-firestore", "the notebook"))[0]), /cites no file/);
  assert.throws(() => moduleFor("firebase-hosting"));
  // The same function passes a real row.
  checkRow(builtWithRows(table("cloud-firestore", "`ios/Carnet/Ledger/FirestoreLedgerStore.swift`"))[0]);
  // A model the app doesn't default to fails, even when a comment in the config names it.
  const commented = `  /// "gemini-9-nope" was tried once.\n  static let defaultModel = "gemini-4-hydrogen"\n`;
  assert.deepEqual([...defaultModels(commented)], ["gemini-4-hydrogen"]);
  assert.throws(() => checkModels(namedModels("Written by `gemini-9-nope`."), defaultModels(commented)), /gemini-9-nope/);
  // Every key of a list is checked, not only the first; a value after the list is not a key.
  const listed = "(Remote Config `fast_model`, `no_such_key`) and Remote Config `appcheck_limited_use` (published `false`)";
  assert.deepEqual(namedKeys(listed), ["fast_model", "no_such_key", "appcheck_limited_use"]);
  assert.throws(() => checkKeys(namedKeys(listed), template, declaredKeys(keySource)), /no_such_key/);
  assert.throws(() => checkKeys(["fast_model"], template, declaredKeys("  // static let fastModelKey = \"fast_model\"\n")), /never declares it/);
});

test("the README makes no App Check enforcement claim the project doesn't back", () => {
  // On 2026-11-24 the project answered a model request that carried no App Check token, so these lines
  // were false then. Enforcement, once on, is stated in the Security table's own row.
  for (const phrase of ["Firebase AI Logic enforces it", "AI Logic enforcement on", "Only the Carnet app can call the models"]) {
    assert.ok(!readme.includes(phrase), `the README says "${phrase}"`);
  }
});

/** The value of one `static let <name> = "…"` declaration in a Swift file. */
export function swiftString(swift: string, name: string): string | undefined {
  return swift.match(new RegExp(`^\\s*static let ${name}(?:: \\w+)? = "([^"]*)"`, "m"))?.[1];
}

test("the README states the cloud model order the app uses", () => {
  // The plan and the scenes ask hydrogen first and the fast model after it; a review asks the fast
  // model first (order C) and hydrogen only as a second opinion. Template and in-app defaults agree.
  const hydrogen = "gemini-4-hydrogen";
  const fast = "gemini-3.5-flash-lite";
  assert.equal(swiftString(config, "defaultModel"), hydrogen);
  assert.equal(swiftString(config, "defaultSceneModel"), hydrogen);
  assert.equal(swiftString(config, "defaultReviewModel"), hydrogen);
  assert.equal(swiftString(config, "defaultFastModel"), fast);
  const reviewer = readFileSync("ios/Carnet/Check/CallReviewer.swift", "utf8");
  assert.match(reviewer, /^\s*static let defaultOrder: Order = \.fastFirst$/m);
  const value = (k: string) => (template.parameters[k] as { defaultValue: { value: string } }).defaultValue.value;
  assert.deepEqual([value("hybrid_cloud_model"), value("scene_model"), value("review_model"), value("fast_model"), value("review_order")], [hydrogen, hydrogen, hydrogen, fast, "C"]);
  const featureRow = (label: string) => readme.split("\n").find((l) => l.startsWith(`| ${label} |`)) ?? "";
  const firstThenFast = `Asks \`${hydrogen}\` first and \`${fast}\` when hydrogen is unavailable`;
  assert.ok(featureRow("Plan the week from a month of mistakes").includes(firstThenFast));
  assert.ok(featureRow("Write the weekly listening scenes").includes(firstThenFast));
  assert.ok(featureRow("Challenge a correction").includes(`| \`${fast}\`; \`${hydrogen}\` only when flash-lite can't settle it.`));
});

/** Whether a README says App Check is enforced ("enforced") or built and not enforced ("built"), from
 * its Security rows and its Built with Firebase row; throws if they disagree or say neither. */
export function appCheckStatus(markdown: string): "built" | "enforced" {
  const row = (label: string) => markdown.split("\n").find((l) => l.startsWith(`| ${label} |`)) ?? "";
  const token = row("App Check token on every Firebase AI Logic request");
  const enforced = row("App Check enforced on Firebase AI Logic");
  const tag = builtWithRows(markdown).find((r) => r[0] === "firebase-app-check")?.join(" | ") ?? "";
  const dated = /\*\*Enforced \(\d{4}-\d{2}-\d{2}\)/;
  if (token.includes("| **Built, not enforced yet.**") && enforced.includes("| **Not yet.**") && tag.includes("Enforcement is not on yet")) return "built";
  if (dated.test(token) && dated.test(enforced) && tag.includes("Enforced")) return "enforced";
  throw new assert.AssertionError({ message: "the App Check rows disagree, or an Enforced row has no date (YYYY-MM-DD)" });
}

test("App Check is described one way everywhere: built and not enforced, or enforced with a date", () => {
  assert.equal(appCheckStatus(readme), "built");
  for (const phrase of ["App Check is enforced", "enforced App Check"]) assert.ok(!readme.includes(phrase), `the README says "${phrase}"`);
});

test("negative control: an App Check claim without a date, or rows that disagree, fail", () => {
  const security = (a: string, b: string) => `| App Check token on every Firebase AI Logic request | ${a} |\n| App Check enforced on Firebase AI Logic | ${b} |\n`;
  const tag = (t: string) => `## Built with Firebase\n\n| Tag | P | W | Code | See |\n|---|---|---|---|---|\n| firebase-app-check | x | ${t} | c | z |\n\n## Next\n`;
  assert.equal(appCheckStatus(tag("Enforcement is not on yet") + security("**Built, not enforced yet.** x", "**Not yet.** y")), "built");
  assert.equal(appCheckStatus(tag("Enforced on Firebase AI Logic") + security("**Enforced (2026-11-25).** x", "**Enforced (2026-11-25)** y")), "enforced");
  assert.throws(() => appCheckStatus(tag("Enforced") + security("**Enforced.** x", "**Enforced (2026-11-25)** y")), /no date/);
  assert.throws(() => appCheckStatus(tag("Enforcement is not on yet") + security("**Built, not enforced yet.** x", "**Enforced (2026-11-25)** y")), /disagree/);
});

test("the 30-day clean-up of anonymous accounts is stated in the README and in onboarding", () => {
  const known = readme.slice(readme.indexOf("## What we'll tell you before you find it"));
  assert.ok(known.includes("**Your notebook starts again empty 30 days after Carnet made your anonymous account**"));
  assert.ok(readme.includes("**Anonymous accounts are deleted 30 days after they were created**"), "What's stored says it");
  const onboarding = readFileSync("ios/Carnet/FirstRun/OnboardingView.swift", "utf8");
  assert.ok(onboarding.includes("\"Anonymous accounts are deleted 30 days after they were created. After that nobody can read that account's mistake log, and the app starts a new, empty notebook under a new account.\""));
});
