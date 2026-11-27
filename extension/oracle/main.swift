// Oracle: carnet's own Swift gate (ios/Carnet: AnswerChecker, CheckPresentation, CheckResult, Lexicon; only
// Lexicon.shared is patched by run-oracle.ts to read CARNET_LEXICON) run on every entry of a corpus file.
// Writes the three views the app exports: checked, check (the dictionary report) and shown.
import Foundation

struct Row: Encodable {
  let source: String
  let id: String
  let checked: ExportOutput
  let check: CheckReport
  let shown: ExportOutput
}

let args = CommandLine.arguments
let corpus = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[1]))) as! [[String: Any]]
var rows: [Row] = []
for e in corpus {
  let raw = e["raw"] as! [String: Any]
  let mistakes = (raw["mistakes"] as! [[String: Any]]).map { m in
    Mistake(
      span: m["span"] as! String, type: m["type"] as! String,
      facts: (m["facts"] as! [[String: Any]]).map {
        GrammarFact(kind: $0["kind"] as! String, word: $0["word"] as! String, value: $0["value"] as! String, tense: $0["tense"] as! String, person: $0["person"] as! Int)
      },
      correction: m["correction"] as! String, explanation: m["explanation"] as! String)
  }
  let result = CheckResult(corrected: raw["corrected"] as! String, mistakes: mistakes)
  let (checked, report) = AnswerChecker.check(result)
  let p = CheckPresentation(input: e["input"] as! String, checked: checked, report: report)
  rows.append(Row(source: e["source"] as! String, id: e["id"] as! String, checked: ExportOutput(checked), check: report, shown: ExportOutput(p)))
}
let enc = JSONEncoder()
enc.outputFormatting = [.sortedKeys]
try enc.encode(rows).write(to: URL(fileURLWithPath: args[2]))
print("oracle rows:", rows.count)
