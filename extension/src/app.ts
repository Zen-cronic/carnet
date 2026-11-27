// The popup and the side panel share this page: a French sentence in, the gate's cards out. The model runs
// in the page itself (Chrome's Prompt API is available to extension pages), never in a server.
import { ai } from "./firebase.ts";
import { createChecker, modelState, type Checker, type ModelState } from "./model/check.ts";
import { Lexicon, type LexiconFile } from "./gate/lexicon.ts";
import { runGate } from "./gate/gate.ts";
import { availabilityView, errorMessage, inputProblem, resultView, MAX_CHARS } from "./ui/view.ts";
import { renderAvailability, renderError, renderResult } from "./ui/render.ts";
import lexiconUrl from "../../lexicon/data/lexicon-fr.json?url";

export const EXAMPLE = "Le bus a arrivé à la gare à huit heures.";

export interface Page {
  form: HTMLFormElement;
  input: HTMLTextAreaElement;
  button: HTMLButtonElement;
  status: HTMLElement;
  out: HTMLElement;
  example?: HTMLButtonElement;
  origin?: HTMLElement;
}

export function grab(): Page {
  const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
  return { form: $("check-form"), input: $("sentence"), button: $("check"), status: $("model-status"), out: $("out"), example: $("example") ?? undefined, origin: $("origin") ?? undefined };
}

let lexicon: Promise<Lexicon> | null = null;
const loadLexicon = () => (lexicon ??= fetch(lexiconUrl).then((r) => r.json() as Promise<LexiconFile>).then((f) => new Lexicon(f)));

let checker: Promise<Checker> | null = null;
let downloadProgress: number | null = null;

export async function mount(page: Page): Promise<{ check: (text: string, origin?: string) => Promise<void> }> {
  page.input.maxLength = MAX_CHARS;
  // Until Chrome says its model is ready, the Check button stays off (it starts disabled in the HTML).
  let state: ModelState = "unavailable";
  let ready = false;
  const busy = (on: boolean, label = "Check") => {
    page.button.disabled = on || !ready || state !== "available";
    page.button.textContent = on ? "Checking on this computer…" : label;
  };

  const showState = () => {
    if (!ready) return;
    const v = availabilityView(state, downloadProgress);
    page.status.innerHTML = v ? renderAvailability(v) : "";
    page.status.hidden = !v;
    busy(false);
    page.status.querySelector<HTMLButtonElement>("[data-action=download]")?.addEventListener("click", () => void download());
  };

  // A model download needs a click (Chrome's rule), so it only starts from the button.
  const download = async () => {
    state = "downloading";
    downloadProgress = 0;
    showState();
    try {
      checker ??= createChecker(ai, (p) => { downloadProgress = p; showState(); });
      await checker;
    } catch (e) {
      checker = null;
      page.out.innerHTML = renderError(errorMessage(String(e)));
    }
    state = await modelState();
    downloadProgress = null;
    showState();
  };

  // While Chrome downloads in the background, look again every few seconds.
  const poll = setInterval(async () => {
    if (!ready) return;
    if (state === "available" || state === "unavailable" || state === "no-api") return clearInterval(poll);
    if (state === "downloading" && downloadProgress !== null) return;
    const next = await modelState();
    if (next !== state) { state = next; showState(); }
  }, 3000);

  const check = async (text: string, origin?: string) => {
    if (page.origin) {
      page.origin.textContent = origin ? `From ${origin}` : "";
      page.origin.hidden = !origin;
    }
    const problem = inputProblem(text);
    if (problem) { page.out.innerHTML = renderError(problem); return; }
    if (state !== "available") { showState(); page.out.innerHTML = renderError(errorMessage("not available")); return; }
    busy(true);
    page.out.innerHTML = `<p class="checking">Gemini Nano is reading your sentence on this computer…</p>`;
    try {
      const sentence = text.trim();
      checker ??= createChecker(ai);
      const [c, lex] = await Promise.all([checker, loadLexicon()]);
      const attempt = await c.check(sentence);
      if (!attempt.ok) { page.out.innerHTML = renderError(errorMessage(attempt.error)); return; }
      if (attempt.inferenceSource !== "on_device") { page.out.innerHTML = renderError(errorMessage("not available")); return; }
      const { presentation } = runGate(sentence, attempt.raw, lex);
      page.out.innerHTML = renderResult(resultView(presentation, attempt.ms / 1000, attempt.retried));
      page.out.firstElementChild?.scrollIntoView({ block: "start", behavior: "smooth" });
    } catch (e) {
      checker = null;
      page.out.innerHTML = renderError(errorMessage(e instanceof Error ? `${e.name}: ${e.message}` : String(e)));
    } finally {
      busy(false);
    }
  };

  page.form.addEventListener("submit", (e) => { e.preventDefault(); void check(page.input.value); });
  page.input.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) { e.preventDefault(); void check(page.input.value); }
  });
  page.example?.addEventListener("click", () => { page.input.value = EXAMPLE; page.input.focus(); });
  state = await modelState();
  ready = true;
  showState();
  // Warm the dictionary while the learner types.
  void loadLexicon();
  return { check };
}
