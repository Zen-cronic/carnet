import Foundation
import FoundationModels
import os

/// One tool call made by the on-device model during a check, kept so the app can show it
/// ("checked: problème, masculin") and so code can confirm each stated fact was looked up.
struct ToolCallRecord: Codable, Sendable, Hashable {
  let tool: String
  let args: [String: String]
  let result: String
}

final class ToolCallLog: Sendable {
  private let calls = OSAllocatedUnfairLock<[ToolCallRecord]>(initialState: [])

  func append(_ record: ToolCallRecord) {
    calls.withLock { $0.append(record) }
  }

  var all: [ToolCallRecord] {
    calls.withLock { $0 }
  }
}

/// Noun gender and plural from the bundled dictionary.
struct LookupNounTool: FoundationModels.Tool {
  let name = "lookupNoun"
  let description = "Look up a French noun in the dictionary. Returns its gender (masculin or féminin) and plural. Call it before stating the gender of any noun."
  let log: ToolCallLog

  @Generable
  struct Arguments {
    @Guide(description: "The noun alone, in the singular, without an article. Example: problème")
    var noun: String
  }

  func call(arguments: Arguments) async throws -> String {
    let result: String
    if let fact = Lexicon.shared.lookupNoun(arguments.noun) {
      let gender = switch fact.gender {
      case "m": "masculin (un/le \(fact.lemma))"
      case "f": "féminin (une/la \(fact.lemma))"
      default: "masculin ou féminin selon le sens"
      }
      result = "\(fact.lemma): \(gender); pluriel: \(fact.plural ?? "?")"
    } else {
      result = "\(arguments.noun): not in the dictionary; do not state its gender"
    }
    log.append(ToolCallRecord(tool: name, args: ["noun": arguments.noun], result: result))
    return result
  }
}

/// A verb's full table: auxiliary, past participle and the five simple tenses.
/// It takes only the infinitive, so the model never has to guess which tense to ask for.
struct ConjugateTool: FoundationModels.Tool {
  let name = "conjugate"
  let description = "Look up a French verb in the dictionary. Returns its auxiliary (être or avoir), past participle and its présent, imparfait, futur, conditionnel and subjonctif forms. Call it before stating any verb form or auxiliary."
  let log: ToolCallLog

  @Generable
  struct Arguments {
    @Guide(description: "The infinitive. Example: aller")
    var verb: String
  }

  func call(arguments: Arguments) async throws -> String {
    let result = ConjugateTool.table(for: arguments.verb, lexicon: .shared)
    log.append(ToolCallRecord(tool: name, args: ["verb": arguments.verb], result: result))
    return result
  }

  static func table(for verb: String, lexicon: Lexicon) -> String {
    let (v, reflexive) = Lexicon.stripReflexive(verb)
    guard let entry = lexicon.verbs[v], let aux = lexicon.auxiliary(of: verb) else {
      return "\(verb): not in the dictionary; do not state its forms"
    }
    let auxText = aux == "both" ? "être (avoir when it has a direct object)" : aux
    var lines = ["\(reflexive ? "se " : "")\(v): auxiliaire \(auxText); participe passé \(entry.pp ?? "?")"]
    if let pp = entry.pp, aux != "avoir" {
      let forms = [(false, true), (true, false), (true, true)].map { Lexicon.agree(participle: pp, auxiliary: "être", feminine: $0.0, plural: $0.1) }
      lines.append("with être the participle agrees: \(pp), \(forms[1]), \(forms[0]), \(forms[2])")
    }
    let rows: [(String, [String?]?)] = [("présent", entry.pres), ("imparfait", entry.impf), ("futur", entry.fut), ("conditionnel", entry.cond), ("subjonctif", entry.subj)]
    for (label, row) in rows {
      guard let row else { continue }
      let cells = zip(Lexicon.persons, row).map { "\($0) \($1 ?? "?")" }
      lines.append("\(label): \(cells.joined(separator: ", "))")
    }
    return lines.joined(separator: "\n")
  }
}

/// Past participle agreement with the subject.
struct AgreementTool: FoundationModels.Tool {
  let name = "agreement"
  let description = "Give the past participle of a French verb agreed with its subject in the passé composé. Call it before stating a participle ending (allé, allée, allés, allées)."
  let log: ToolCallLog

  @Generable
  struct Arguments {
    @Guide(description: "The infinitive. Example: tomber")
    var verb: String
    @Guide(description: "The subject's gender", .anyOf(["masculin", "féminin"]))
    var subjectGender: String
    @Guide(description: "The subject's number", .anyOf(["singulier", "pluriel"]))
    var subjectNumber: String
  }

  func call(arguments: Arguments) async throws -> String {
    let lex = Lexicon.shared
    let result: String
    let (v, _) = Lexicon.stripReflexive(arguments.verb)
    if let aux = lex.auxiliary(of: arguments.verb), let pp = lex.verbs[v]?.pp {
      let feminine = Lexicon.normalize(arguments.subjectGender).hasPrefix("f")
      let plural = Lexicon.normalize(arguments.subjectNumber).hasPrefix("p")
      if aux == "avoir" {
        result = "\(v) uses avoir: the participle \(pp) does not agree with the subject"
      } else {
        let form = Lexicon.agree(participle: pp, auxiliary: "être", feminine: feminine, plural: plural)
        result = "\(v) uses être: participle agreed with a \(feminine ? "feminine" : "masculine") \(plural ? "plural" : "singular") subject = \(form)"
      }
    } else {
      result = "\(arguments.verb): not in the dictionary; do not state its participle"
    }
    log.append(ToolCallRecord(tool: name, args: ["verb": arguments.verb, "subjectGender": arguments.subjectGender, "subjectNumber": arguments.subjectNumber], result: result))
    return result
  }
}
