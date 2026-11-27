// The gate as the app runs it after every answer (SentenceChecker.check + CheckView): the model proposes,
// AnswerChecker rules on every grammar fact, CheckPresentation decides what the screen shows.
import { Lexicon, type LexiconFile } from "./lexicon.ts";
import { AnswerChecker, type CheckResult, type CheckReport } from "./answer-checker.ts";
import { CheckPresentation, exportPresentation, exportResult, type ExportOutput } from "./check-presentation.ts";

export interface GateOutcome {
  checked: CheckResult;
  report: CheckReport;
  presentation: CheckPresentation;
  /** The three export views the carnet scorer reads. */
  output: ExportOutput;
  checkedOutput: ExportOutput;
  shown: ExportOutput;
}

export function runGate(input: string, raw: CheckResult, lexicon: Lexicon): GateOutcome {
  const { checked, report } = AnswerChecker.check(raw, lexicon);
  const presentation = new CheckPresentation(input, checked, report, lexicon);
  return { checked, report, presentation, output: exportResult(raw), checkedOutput: exportResult(checked), shown: exportPresentation(presentation) };
}

/** The report as the app exports it (`check` in the kill-test export): nil fields left out. */
export function exportReport(report: CheckReport) {
  return {
    chip: report.chip, confirmed: report.confirmed, corrected: report.corrected, dropped: report.dropped, unverified: report.unverified,
    records: report.records.map((r) => {
      const o: Record<string, unknown> = { kind: r.kind, mistake: r.mistake, source: r.source, stated: r.stated, status: r.status, word: r.word };
      if (r.factIndex !== null) o.factIndex = r.factIndex;
      if (r.dictionary !== null) o.dictionary = r.dictionary;
      return o;
    }),
  };
}

export function makeLexicon(file: LexiconFile): Lexicon {
  return new Lexicon(file);
}
