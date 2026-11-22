// Renders docs/architecture/architecture.html to the PNG sizes the README, the Devpost
// gallery and the video use. Needs Playwright with a Chromium build:
//   npm i --no-save playwright && npx playwright install chromium
//   node docs/architecture/render.mjs
// Optional: PLAYWRIGHT_MODULE points at another Playwright install, CHROMIUM_PATH at a browser,
// and STEPS_DIR writes build-up frames (frame N shows steps 1 to N) at 1920x1080 for the video.
import path from "node:path";
import fs from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const docs = path.resolve(here, "..");
const source = pathToFileURL(path.join(here, "architecture.html")).href;

const { chromium } = await import(process.env.PLAYWRIGHT_MODULE ?? "playwright");
const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});

const sizes = [
  ["architecture.png", 1600, 1000],
  ["architecture-1800x1200.png", 1800, 1200],
  ["architecture-1920x1080.png", 1920, 1080],
];

async function shoot(url, out, width, height) {
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
  await page.goto(url);
  await page.waitForSelector("body[data-ready='1']");
  await page.screenshot({ path: out });
  await page.close();
  console.log("wrote", out);
}

for (const [name, w, h] of sizes) await shoot(source, path.join(docs, name), w, h);

if (process.env.STEPS_DIR) {
  fs.mkdirSync(process.env.STEPS_DIR, { recursive: true });
  for (let n = 1; n <= 8; n++) {
    await shoot(`${source}?step=${n}`, path.join(process.env.STEPS_DIR, `architecture-step-${n}.png`), 1920, 1080);
  }
}

await browser.close();
