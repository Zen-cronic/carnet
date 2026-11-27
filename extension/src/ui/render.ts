// Turns a ResultView into HTML. Every piece of text is escaped: the sentence and the model's words are
// never treated as markup.
import type { Run } from "../gate/check-presentation.ts";
import type { AvailabilityView, CardView, FactView, Mark, ResultView, UpheldView } from "./view.ts";
import { mascot, type Mood } from "./mascot.ts";

export function esc(s: string): string {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

const DEVICE = '<svg viewBox="0 0 16 16" aria-hidden="true"><rect x="2.5" y="3" width="11" height="7.5" rx="1" fill="none" stroke="currentColor" stroke-width="1.6"/><path d="M1 13h14" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';

const ICONS: Record<Mark, string> = {
  check: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3 8.5l3 3 7-7" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  highlighter: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M10.5 2.5l3 3-6.5 6.5H4v-3z M3 14h10" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round"/></svg>',
  cross: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M4 4l8 8M12 4l-8 8" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>',
  question: '<svg viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="6.2" fill="none" stroke="currentColor" stroke-width="1.6"/><path d="M6.2 6.3a1.9 1.9 0 1 1 2.6 1.8c-.5.3-.8.6-.8 1.2" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="11.4" r=".9" fill="currentColor"/></svg>',
};

/** The learner's words in ink; each change struck through in blue with the fix beside it. */
export function renderRuns(runs: Run[]): string {
  return runs.map((r) => {
    switch (r.kind) {
      case "text": return esc(r.text);
      case "kept": return `<mark class="kept">${esc(r.text)}</mark>`;
      case "change":
        return (r.wrong ? `<s class="wrong">${esc(r.wrong)}</s> ` : "") + `<b class="right">${esc(r.right)}</b>`;
    }
  }).join("");
}

/** A spoken version of the marked sentence for screen readers. */
export function spokenRuns(runs: Run[]): string {
  return runs.map((r) => {
    switch (r.kind) {
      case "text": return r.text;
      case "kept": return ` ${r.text}, kept `;
      case "change": return r.wrong ? ` ${r.wrong}, corrected to ${r.right.trim()} ` : ` add ${r.right.trim()} `;
    }
  }).join("");
}

function renderFact(f: FactView): string {
  const cls = ["fact", f.corrected ? "is-corrected" : "", f.removed ? "is-removed" : ""].filter(Boolean).join(" ");
  return `<div class="${cls}"><p class="fact-text">${esc(f.text)}</p><p class="fact-label mark-${f.mark}">${ICONS[f.mark]}<span>${esc(f.label)}</span></p></div>`;
}

function renderChange(wrong: string, right: string): string {
  return `<p class="change">${wrong ? `<s class="wrong">${esc(wrong)}</s> ` : ""}<b class="right">${esc(right || "remove")}</b></p>`;
}

function renderCard(c: CardView): string {
  const parts: string[] = [];
  if (c.change) parts.push(renderChange(c.change.wrong, c.change.right));
  parts.push(...c.facts.map(renderFact));
  if (c.explanation) parts.push(`<div class="model-words"><p class="small-label">What the model wrote (not checked)</p><p>${esc(c.explanation)}</p></div>`);
  if (c.noReason) parts.push(`<p class="muted">The model gave no reason for this change.</p>`);
  return `<article class="card mistake-card">${parts.join("")}</article>`;
}

function renderUpheld(u: UpheldView): string {
  return `<article class="card upheld-card" aria-label="${esc(`${u.words} stays. The change to ${u.rejected} was turned down.`)}">`
    + `<h3>Your words were right</h3>`
    + `<p class="change"><b class="kept-words">${esc(u.words)}</b> <s class="withdrawn">${esc(u.rejected || "remove")}</s></p>`
    + `<p class="fact-text on-highlighter">${esc(u.fact)}</p>`
    + (u.modelSaid ? `<p class="fact-label mark-highlighter">${ICONS.highlighter}<span>The model said ${esc(u.modelSaid)}.</span></p>` : "")
    + `</article>`;
}

/** The drop's mood for a result, as on the iPhone: pen raised at a mistake, highlighter up when the
 * dictionary overruled the model, a smile when nothing was flagged. */
export function resultMood(v: ResultView): Mood {
  const overruled = v.upheld.length > 0 || v.cards.some((c) => c.facts.some((f) => f.corrected));
  if (overruled) return "highlighting";
  return v.cards.length > 0 ? "spotted" : "happy";
}

export function renderResult(v: ResultView): string {
  const page = [`<p class="sentence" aria-label="${esc(spokenRuns(v.runs))}">${renderRuns(v.runs)}</p>`];
  if (v.note) page.push(`<p class="note">${esc(v.note)}</p>`);
  if (v.corrected !== null) page.push(`<div class="corrected"><p class="small-label ink">Corrected</p><p class="corrected-text">${esc(v.corrected)}</p></div>`);
  return `<section class="result" aria-live="polite">`
    + `<div class="result-head"><h2 class="headline">${esc(v.headline)}</h2>${mascot(resultMood(v), 64)}</div>`
    + `<p class="source">${DEVICE}<span>${esc(v.source)}</span></p>`
    + `<div class="page">${page.join("")}</div>`
    + v.cards.map(renderCard).join("")
    + v.upheld.map(renderUpheld).join("")
    + `<details class="details"><summary>Details</summary>${v.details.map((d) => `<p>${esc(d)}</p>`).join("")}</details>`
    + `</section>`;
}

export function renderAvailability(a: AvailabilityView): string {
  const bar = a.state === "downloading"
    ? `<div class="progress" role="progressbar" aria-valuemin="0" aria-valuemax="100"${a.progress === null ? "" : ` aria-valuenow="${a.progress}"`}><span style="width:${a.progress ?? 8}%"></span></div>`
    : "";
  const button = a.action ? `<button type="button" class="primary" data-action="download">${esc(a.action)}</button>` : "";
  const mood = a.state === "unavailable" || a.state === "no-api" ? "asleep" : a.state === "downloading" ? "thinking" : "idle";
  const drop = mascot(mood, 56);
  return `<section class="availability state-${a.state}">${drop}<div class="availability-text"><h2>${esc(a.title)}</h2><p>${esc(a.body)}</p>${bar}${button}</div></section>`;
}

export function renderError(message: string): string {
  return `<section class="error" role="alert">${mascot("failed", 44)}<p>${esc(message)}</p></section>`;
}
