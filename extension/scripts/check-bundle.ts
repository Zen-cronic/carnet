// Checks the built extension in dist/ before it is packaged: Manifest V3, every file the manifest names
// exists, and no code is loaded from the network (no remote scripts, no reCAPTCHA, no App Check, no eval).
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { join, relative } from "node:path";

const dist = new URL("../dist/", import.meta.url).pathname;
const files = (dir: string): string[] => readdirSync(dir).flatMap((n) => { const p = join(dir, n); return statSync(p).isDirectory() ? files(p) : [p]; });
const problems: string[] = [];
const manifest = JSON.parse(readFileSync(join(dist, "manifest.json"), "utf8"));
if (manifest.manifest_version !== 3) problems.push("manifest_version is not 3");
const named = [manifest.background?.service_worker, manifest.action?.default_popup, manifest.side_panel?.default_path, ...Object.values(manifest.icons ?? {})];
for (const f of named) if (typeof f !== "string" || !existsSync(join(dist, f))) problems.push(`manifest names a missing file: ${f}`);
if (manifest.content_security_policy) problems.push("the manifest loosens the default content security policy");
if (manifest.host_permissions?.length) problems.push("the manifest asks for host permissions");

const forbidden: [RegExp, string][] = [
  [/<script[^>]+src=["']https?:/i, "a remote <script>"],
  [/import\(\s*["']https?:/, "a remote import()"],
  [/recaptcha/i, "reCAPTCHA"],
  [/initializeAppCheck|firebaseappcheck\.googleapis|ReCaptchaEnterpriseProvider|ReCaptchaV3Provider/, "App Check"],
  [/\beval\(/, "eval()"],
];
for (const f of files(dist)) {
  if (!/\.(js|html|json)$/.test(f)) continue;
  const text = readFileSync(f, "utf8");
  for (const [re, what] of forbidden) if (re.test(text)) problems.push(`${relative(dist, f)}: ${what}`);
}
// The prompt the measured run used must be in the bundle word for word.
const bundle = files(dist).filter((f) => f.endsWith(".js")).map((f) => readFileSync(f, "utf8")).join("\n");
if (!bundle.includes("You correct French written by a learner.")) problems.push("the check's instructions are missing from the bundle");
if (!bundle.includes("only_on_device")) problems.push("the ONLY_ON_DEVICE inference mode is missing from the bundle");

if (problems.length) { console.error(problems.map((p) => `FAIL ${p}`).join("\n")); process.exit(1); }
console.log(`dist OK: Manifest V3, ${files(dist).length} files, no remote code`);
