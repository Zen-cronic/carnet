// What the result screen says, decided in code from the gate's CheckPresentation. The words follow the
// iPhone's result screen (ios/Carnet/Views/ResultView.swift) so a learner reads the same card on both.
import type { CheckPresentation, FactLine, Run } from "../gate/check-presentation.ts";
import type { ModelState } from "../model/check.ts";

export const MODEL_PLACE = "on this computer by Gemini Nano in Chrome";

export type Mark = "check" | "highlighter" | "cross" | "question";

export interface FactView {
  text: string;
  label: string;
  mark: Mark;
  /** The dictionary overruled the model: the fact goes on the highlighter. */
  corrected: boolean;
  removed: boolean;
}

export interface CardView {
  change: { wrong: string; right: string } | null;
  facts: FactView[];
  /** The model's own words when there is no fact to check, marked as not checked. */
  explanation: string | null;
  noReason: boolean;
}

export interface UpheldView {
  words: string;
  rejected: string;
  fact: string;
  modelSaid: string | null;
}

export interface ResultView {
  headline: string;
  source: string;
  runs: Run[];
  note: string | null;
  corrected: string | null;
  cards: CardView[];
  upheld: UpheldView[];
  details: string[];
}

/** ResultView.FactRow's label for each dictionary outcome. */
export function factLabel(fact: FactLine): string {
  switch (fact.status.kind) {
    case "checked": return "Matches the French dictionary";
    case "fromDictionary": return "Looked up in the French dictionary";
    case "corrected": return `Corrected by dictionary. The model said ${fact.status.modelSaid}.`;
    case "removed": return "Removed. The dictionary disagrees and has no single answer.";
    case "unchecked": return "Not checked. This word isn't in the dictionary.";
  }
}

function factMark(fact: FactLine): Mark {
  switch (fact.status.kind) {
    case "checked": case "fromDictionary": return "check";
    case "corrected": return "highlighter";
    case "removed": return "cross";
    case "unchecked": return "question";
  }
}

export function factView(fact: FactLine): FactView {
  return { text: fact.text, label: factLabel(fact), mark: factMark(fact), corrected: fact.status.kind === "corrected", removed: fact.status.kind === "removed" };
}

/** SourceLine.text, with Chrome's built-in model in place of Apple's. */
export function sourceLine(p: Pick<CheckPresentation, "isClean" | "upheld" | "chip">): string {
  if (p.isClean) return p.upheld.length === 0 ? `Checked ${MODEL_PLACE}` : `Checked ${MODEL_PLACE}, then against a French dictionary`;
  if (p.chip === "unchecked") return `Fixed ${MODEL_PLACE}`;
  return `Fixed ${MODEL_PLACE}, checked against a French dictionary`;
}

export function headline(p: Pick<CheckPresentation, "isClean" | "upheld" | "cards">): string {
  if (p.isClean) return p.upheld.length === 0 ? "Nothing flagged" : "Nothing to fix";
  return p.cards.length === 1 ? "1 thing to fix" : `${p.cards.length} things to fix`;
}

export function resultView(p: CheckPresentation, seconds: number, retried = false): ResultView {
  let note: string | null = null;
  if (p.isClean) {
    note = p.upheld.length === 0
      ? "The model suggested no fixes. The dictionary only checks the fixes it suggests, so a mistake can still slip through."
      : "The dictionary turned down the model's change, so your sentence stays as you wrote it. It only checks the fixes the model suggests, so a mistake can still slip through.";
  } else if (p.chip === "unchecked") {
    note = "The dictionary had nothing to check here. It looks up noun genders, verb forms and être or avoir.";
  }
  const cards: CardView[] = p.cards.map((c) => {
    const facts = c.facts.map(factView);
    const explanation = facts.length === 0 && c.explanation ? c.explanation : null;
    return {
      // The sentence already marks each change; only a card without a fact repeats it, and only when there are several.
      change: p.cards.length > 1 && facts.length === 0 ? { wrong: c.wrong, right: c.right } : null,
      facts,
      explanation,
      noReason: facts.length === 0 && !explanation,
    };
  });
  const upheld: UpheldView[] = p.upheld.map((u) => ({
    words: u.words,
    rejected: u.rejected,
    fact: u.fact.text,
    modelSaid: u.fact.status.kind === "corrected" ? u.fact.status.modelSaid : null,
  }));
  const details = [
    `Took ${seconds.toFixed(1)} seconds`,
    "Ran through Firebase AI Logic, on this computer only. Nothing was sent anywhere.",
  ];
  if (retried) details.push("The first answer came back incomplete, so the model was asked once more.");
  return { headline: headline(p), source: sourceLine(p), runs: p.runs, note, corrected: p.isClean ? null : p.corrected, cards, upheld, details };
}

/** The plain words for a check that didn't finish (CheckView's error copy, for Chrome). */
export function errorMessage(error: string): string {
  if (error === "decodingFailure") return "The model's answer came back incomplete, twice. Try again, or shorten the text.";
  if (/QuotaExceeded|too large|too long|exceed/i.test(error)) return "The text is too long for the on-device model. Check one or two sentences at a time.";
  if (/API_NOT_ENABLED|not available|unavailable|unsupported/i.test(error)) return "Chrome's built-in model isn't ready on this computer, so nothing was checked.";
  return "Something went wrong during the check. Try again.";
}

export interface AvailabilityView {
  state: ModelState;
  title: string;
  body: string;
  action: string | null;
  progress: number | null;
}

const NOTHING_SENT = "Nothing you type is sent anywhere: there is no cloud fallback in this extension.";

/** What the panel says for each state of Chrome's built-in model. `null` when it is ready. */
export function availabilityView(state: ModelState, progress: number | null = null): AvailabilityView | null {
  switch (state) {
    case "available":
      return null;
    case "downloadable":
      return {
        state, progress: null, action: "Download the model",
        title: "Chrome needs its built-in model first",
        body: `Chrome downloads Gemini Nano once, from Google (a few GB). After that every check runs on this computer. ${NOTHING_SENT}`,
      };
    case "downloading": {
      const pct = progress === null ? null : Math.max(0, Math.min(100, Math.round(progress * 100)));
      return {
        state, progress: pct, action: null,
        title: pct === null ? "Chrome is downloading its built-in model" : `Chrome is downloading its built-in model, ${pct}%`,
        body: `Keep this panel open. Checks start when the download ends. ${NOTHING_SENT}`,
      };
    }
    case "unavailable":
      return {
        state, progress: null, action: null,
        title: "This Chrome can't run the built-in model",
        body: `Carnet needs Chrome with its built-in model, Gemini Nano, on a supported desktop (Windows, macOS or Linux with enough memory and free disk space). ${NOTHING_SENT}`,
      };
    case "no-api":
      return {
        state, progress: null, action: null,
        title: "This browser has no built-in model",
        body: `Carnet needs a recent desktop Chrome with its built-in model, Gemini Nano. ${NOTHING_SENT}`,
      };
  }
}

export const MAX_CHARS = 600;

/** Trims the text and says why it can't be checked, if it can't. */
export function inputProblem(text: string): string | null {
  const t = text.trim();
  if (!t) return "Type or paste a sentence in French.";
  if ([...t].length > MAX_CHARS) return `Check one or two sentences at a time (up to ${MAX_CHARS} characters).`;
  return null;
}
