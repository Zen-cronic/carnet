// Zips dist/ into release/carnet-chrome-extension-<short commit>.zip, after checking it. Refuses to package
// from a tree with uncommitted changes, so the zip's name always points at the code inside it.
import { execFileSync } from "node:child_process";
import { mkdirSync, rmSync } from "node:fs";
import { resolve } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const git = (...a: string[]) => execFileSync("git", a, { cwd: root, encoding: "utf8" }).trim();
if (git("status", "--porcelain", "--", ".")) throw new Error("extension/ has uncommitted changes; commit first");
const sha = git("rev-parse", "--short=7", "HEAD");
execFileSync("npm", ["run", "build"], { cwd: root, stdio: "inherit" });
mkdirSync(resolve(root, "release"), { recursive: true });
const zip = resolve(root, "release", `carnet-chrome-extension-${sha}.zip`);
rmSync(zip, { force: true });
execFileSync("zip", ["-r", "-X", "-q", zip, "."], { cwd: resolve(root, "dist") });
console.log(zip);
