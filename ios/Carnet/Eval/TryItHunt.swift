#if DEBUG
  import Foundation
  import UIKit

  /// Looks for a daily-life sentence that shows "Your words were right" live: each correct sentence goes
  /// through the everyday check (on-device, no tools) twice, and the export records the model's raw answer
  /// and how many changes the dictionary turned down. Started with `-tryIt -tryItHunt`; writes
  /// `Documents/try-it-hunt-<time>.json`.
  enum TryItHunt {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-tryItHunt") }

    /// `-tryItHunt 2` runs the second round (nouns the model called feminine in the first), once each:
    /// greedy decoding gave the same answer twice for all 25 sentences of round 1. `-tryItHunt 3` reads
    /// its sentences from `Documents/try-it-hunt-sentences.json` (a JSON array of strings, copied onto a
    /// device with `devicectl device copy to`), so a device hunt needs no rebuild per list.
    static var round: Int {
      switch UserDefaults.standard.integer(forKey: "tryItHunt") {
      case 2: 2
      case 3: 3
      default: 1
      }
    }

    /// Runs per sentence: round 1 asks twice, the others once, unless `-tryItHuntRuns N` says otherwise.
    static var runs: Int {
      let n = UserDefaults.standard.integer(forKey: "tryItHuntRuns")
      if n >= 1 { return min(n, 5) }
      return round == 1 ? 2 : 1
    }

    static var fileSentences: [String] {
      let url = URL.documentsDirectory.appending(path: "try-it-hunt-sentences.json")
      guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([String].self, from: data) else {
        print("[try-it-hunt] Documents/try-it-hunt-sentences.json is missing or not a JSON array of strings")
        return []
      }
      return list
    }

    static let round2 = [
      "J'ai oublié mon parapluie au bureau.",
      "Le parapluie est dans la voiture.",
      "Je cherche un dentifrice à la menthe.",
      "Cet été, je travaille dans un café.",
      "L'été dernier, j'ai visité Ottawa.",
      "Le dentifrice est sur l'étagère.",
      "Mon parapluie est cassé.",
      "J'ai acheté un parapluie rouge.",
      "Je range la salle de classe après le cours.",
      "La salle de sport ouvre à six heures.",
      "Le musée est fermé aujourd'hui.",
      "Je prends le métro tous les matins.",
      "J'ai perdu ma clé USB à l'école.",
      "Le problème, c'est l'horaire du bus.",
      "Ce modèle de téléphone est cher.",
      "J'ai un rendez-vous chez le dentiste.",
      "Le collège est près de chez moi.",
      "Le manège du parc est fermé.",
      "J'ai lu un magazine dans le train.",
      "Le stage commence en janvier.",
    ]

    static let sentences = [
      "Après le cours, je range la salle.",
      "J'ai acheté un nouveau téléphone au magasin.",
      "Nous sommes allés à la bibliothèque après les cours.",
      "Le musée ferme à dix-sept heures.",
      "J'ai laissé mon parapluie dans le métro.",
      "La fin de semaine, je fais le ménage.",
      "Je cherche la clé de mon casier.",
      "Il y a un problème avec mon horaire.",
      "J'ai oublié mon livre dans la classe.",
      "Elle est arrivée en retard au travail.",
      "Nous sommes restés au café jusqu'à minuit.",
      "Le magasin est fermé le dimanche.",
      "Le lycée organise une fête vendredi.",
      "J'ai payé la facture d'électricité.",
      "Le silence de la bibliothèque m'aide à étudier.",
      "J'ai acheté du dentifrice à la pharmacie.",
      "Le groupe d'étude commence à six heures.",
      "Ils sont descendus du bus devant l'école.",
      "Je suis passé à la banque ce matin.",
      "Le choix du restaurant était difficile.",
      "La plage était pleine de monde samedi.",
      "Mon équipe a gagné le match hier soir.",
      "Le programme du cours est sur le site.",
      "J'ai trouvé un stage pour l'été.",
      "Je mets le fromage dans le frigo.",
    ]

    struct Row: Encodable {
      let sentence: String
      let run: Int
      let corrected: String
      let mistakes: [String]
      let cards: Int
      let upheld: [String]
      let modelVersion: String
      let ms: Int
      let error: String?
      /// The cards the screen shows: "wrong -> right [fact (status)]".
      var cardDetail: [String] = []
      /// Each turned-down change: the learner's words, the model's rejected change, the dictionary's fact
      /// and what the model said instead.
      var upheldDetail: [UpheldDetail] = []
      /// Facts the dictionary corrected or dropped anywhere in the answer, shown or not.
      var factsCorrected = 0
      var factsDropped = 0
    }

    struct UpheldDetail: Encodable {
      let words: String
      let rejected: String
      let dictionary: String
      let modelSaid: String?
    }

    private static func label(_ s: CheckPresentation.FactLine.Status) -> String {
      switch s {
      case .checked: "checked"
      case let .corrected(said): "corrected, model said \(said)"
      case .removed: "removed"
      case .unchecked: "unchecked"
      case .fromDictionary: "from dictionary"
      }
    }

    @MainActor
    static func run() async {
      // The on-device model only answers while the app is in front, so keep the screen on.
      UIApplication.shared.isIdleTimerDisabled = true
      defer { UIApplication.shared.isIdleTimerDisabled = false }
      var rows: [Row] = []
      let list = switch round {
      case 2: round2
      case 3: fileSentences
      default: sentences
      }
      for sentence in list {
        for n in 1 ... runs {
          do {
            let outcome = try await SentenceChecker(route: .onDeviceOnly, tools: .default).check(sentence)
            let p = CheckPresentation(input: sentence, checked: outcome.checked, report: outcome.report)
            var row = Row(
              sentence: sentence, run: n, corrected: outcome.result.corrected,
              mistakes: outcome.result.mistakes.map { "\($0.span) -> \($0.correction) [\($0.facts.map { "\($0.kind) \($0.word) \($0.value)" }.joined(separator: "; "))]" },
              cards: p.cards.count, upheld: p.upheld.map(\.sentence), modelVersion: outcome.modelVersion,
              ms: Int(outcome.latency.components.seconds * 1000 + outcome.latency.components.attoseconds / 1_000_000_000_000_000), error: nil
            )
            row.cardDetail = p.cards.map { c in "\(c.wrong) -> \(c.right) [\(c.facts.map { "\($0.text) (\(label($0.status)))" }.joined(separator: "; "))]" }
            row.upheldDetail = p.upheld.map { u in
              var said: String?
              if case let .corrected(s) = u.fact.status { said = s }
              return UpheldDetail(words: u.words, rejected: u.rejected, dictionary: u.fact.text, modelSaid: said)
            }
            row.factsCorrected = outcome.report.corrected
            row.factsDropped = outcome.report.dropped
            rows.append(row)
          } catch {
            rows.append(Row(sentence: sentence, run: n, corrected: "", mistakes: [], cards: 0, upheld: [], modelVersion: "", ms: 0, error: String(describing: error)))
          }
          print("[try-it-hunt] \(sentence) run \(n): upheld \(rows.last?.upheld ?? []) cards \(rows.last?.cards ?? 0)")
        }
      }
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
      let url = URL.documentsDirectory.appending(path: "try-it-hunt-r\(round)-\(stamp).json")
      try? encoder.encode(rows).write(to: url)
      print("[try-it-hunt] done \(url.lastPathComponent)")
    }
  }
#endif
