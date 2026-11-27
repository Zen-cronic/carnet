// The ink drop from the iPhone app (ios/Carnet/Design/InkDrop.swift), redrawn as inline SVG so it stays sharp
// at any size and needs no image request. Colours come from CSS variables (--drop, --drop-line, --pen,
// --highlighter), so dark mode swaps them in style.css. Decorative only: always aria-hidden.

export type Mood = "idle" | "happy" | "spotted" | "highlighting" | "thinking" | "asleep" | "failed";

const BODY = "M56 16C50 32 22 54 22 78c0 20 15 32 34 32s34-12 34-32C90 54 62 32 56 16z";
const CURL = "M56 16c-3-7 4-12 9-8 3 3 0 7-3 5";
const SLUMP = "M56 46C44 52 14 64 14 86c0 16 18 24 42 24s42-8 42-24C98 64 68 52 56 46z";

const line = (d: string, w = 4) => `<path d="${d}" fill="none" stroke="var(--drop-line)" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;
const white = (d: string, w = 3.4) => `<path d="${d}" fill="none" stroke="#fff" stroke-width="${w}" stroke-linecap="round"/>`;
const feet = `<ellipse cx="45" cy="110" rx="7" ry="3.6" fill="var(--drop-line)"/><ellipse cx="67" cy="110" rx="7" ry="3.6" fill="var(--drop-line)"/>`;
const eyes = (dy = 0, r = 1) =>
  `<ellipse cx="45" cy="74" rx="${7 * r}" ry="${8 * r}" fill="#fff"/><ellipse cx="67" cy="74" rx="${7 * r}" ry="${8 * r}" fill="#fff"/>`
  + `<circle cx="46.5" cy="${76 + dy}" r="3.6" fill="#111"/><circle cx="68.5" cy="${76 + dy}" r="3.6" fill="#111"/>`;
// A fountain pen held upright beside the body, nib down.
const pen = `<path d="M94 50l6 2-7 33-5-1z" fill="#111" stroke="var(--drop-line)" stroke-width="1.6" stroke-linejoin="round"/>`
  + `<path d="M88 84l5 1-3 8z" fill="#d9d9d9" stroke="#111" stroke-width="1.2" stroke-linejoin="round"/>`
  + line("M88 80l-4 3", 4);
const penRaised = `<path d="M96 36l6 2-6 30-5-1z" fill="#111" stroke="var(--drop-line)" stroke-width="1.6" stroke-linejoin="round"/>`
  + `<path d="M91 66l5 1-3 8z" fill="#d9d9d9" stroke="#111" stroke-width="1.2" stroke-linejoin="round"/>`
  + line("M89 72l-3 4", 4);
const highlighter = `<path d="M92 44l11 3-7 30-11-3z" fill="var(--highlighter)" stroke="#111" stroke-width="2.4" stroke-linejoin="round"/>`
  + `<path d="M92 44l11 3 1-6-10-3z" fill="#111"/>` + line("M86 76l-2 4", 4);
const leftArm = line("M24 86l-8 7", 4);

function parts(mood: Mood): string {
  switch (mood) {
    case "idle":
      return eyes() + white("M51 89q5 4 10 0") + pen + leftArm;
    case "happy":
      return white("M39 76q6-7 12 0") + white("M61 76q6-7 12 0") + white("M49 88q7 6 14 0") + pen + leftArm;
    case "spotted":
      return eyes(0, 1.15) + white("M37 61q8-6 16 0", 3) + white("M59 61q8-6 16 0", 3) + `<ellipse cx="56" cy="92" rx="3" ry="3.6" fill="#fff"/>`
        + `<rect x="13" y="14" width="7" height="20" rx="3.5" fill="var(--pen)"/><circle cx="16.5" cy="42" r="4" fill="var(--pen)"/>` + penRaised + leftArm;
    case "highlighting":
      return eyes(-1) + white("M50 89q6 5 12 0") + highlighter + leftArm;
    case "thinking":
      return eyes(-4) + white("M51 91h10")
        + `<g class="think-dots"><circle cx="78" cy="22" r="2.6" fill="var(--drop-line)"/><circle cx="86" cy="13" r="3.2" fill="var(--drop-line)"/><circle cx="96" cy="6" r="3.8" fill="var(--drop-line)"/></g>`
        + `<g class="pen-tap">${pen}</g>` + leftArm;
    case "asleep":
      return white("M38 86q6 5 12 0") + white("M62 86q6 5 12 0") + `<circle cx="56" cy="97" r="2.4" fill="#fff"/>`
        + line("M76 24h9l-9 10h9", 3) + line("M90 10h7l-7 8h7", 2.6) + line("M18 98l-8 5", 4) + line("M94 98l8 5", 4);
    case "failed":
      return white("M39 70l10 10M49 70l-10 10") + white("M61 70l10 10M71 70l-10 10") + white("M50 92q6-5 12 0")
        + `<ellipse cx="60" cy="112" rx="38" ry="4.5" fill="var(--drop)" stroke="var(--drop-line)" stroke-width="2"/>`
        + `<path d="M78 108l26-3 1 4-26 3z" fill="#111" stroke="var(--drop-line)" stroke-width="1.4"/>` + leftArm;
  }
}

/** The drop in one mood, at a pixel size. Always decorative. */
export function mascot(mood: Mood, size = 72): string {
  const asleep = mood === "asleep";
  const body = `<path d="${asleep ? SLUMP : BODY}" fill="var(--drop)" stroke="var(--drop-line)" stroke-width="4" stroke-linejoin="round"/>`;
  const curl = asleep ? line("M56 46c-5-5 1-12 7-9 3 2 2 6-1 6", 4) : line(CURL, 4);
  const showFeet = mood === "failed" || asleep ? "" : feet;
  return `<svg class="mascot mood-${mood}" viewBox="0 0 120 120" width="${size}" height="${size}" aria-hidden="true" focusable="false">`
    + showFeet + body + curl + parts(mood) + `</svg>`;
}
