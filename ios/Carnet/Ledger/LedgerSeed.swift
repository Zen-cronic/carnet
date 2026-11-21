#if DEBUG
  import Foundation

  /// Debug builds only: `-seedLedger` writes a week or so of daily-life mistakes through the real store,
  /// so screenshots show the notebook and the "seen before" line. Ids are the ones the app makes, so a
  /// later check of "Je pense que tu as pris la bus ce matin." finds the bus entry from last week.
  @MainActor
  enum LedgerSeed {
    static func applyIfRequested(_ ledger: MistakeLedger) {
      guard ProcessInfo.processInfo.arguments.contains("-seedLedger") else { return }
      for entry in entries(now: Date()) { ledger.put(entry) }
      print("[ledger] seeded \(entries(now: Date()).count) entries")
    }

    static func entries(now: Date) -> [LedgerEntry] {
      func ago(_ days: Double, hour: Double = 0) -> Date { now.addingTimeInterval(-(days * 86400 + hour * 3600)) }
      func entry(_ source: MistakeSource, _ rule: RuleKind, _ lemma: String, _ wrong: String, _ right: String, _ fact: String, _ sentence: String, _ days: [Double]) -> LedgerEntry {
        let seen = days.sorted(by: >).map { ago($0, hour: 2) }
        let draft = MistakeDraft(source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: fact, sentence: sentence)
        return LedgerEntry(
          id: draft.id, source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: fact,
          sentence: sentence, createdAt: seen[0], lastSeenAt: seen[seen.count - 1], count: seen.count,
          seen: seen, overturned: false
        )
      }
      return [
        entry(.write, .gender, "bus", "la bus", "le bus", "bus is masculine", "J'attends la bus devant le café.", [8]),
        entry(.write, .gender, "ordinateur", "une ordinateur", "un ordinateur", "ordinateur is masculine", "J'ai acheté une ordinateur pour le travail.", [20, 9, 2]),
        entry(.write, .gender, "chaise", "un chaise", "une chaise", "chaise is feminine", "Il manque un chaise dans la salle de réunion.", [4]),
        entry(.write, .auxiliary, "arriver", "a arrivé", "est arrivé", "arriver takes être in the passé composé", "Le train a arrivé en retard ce matin.", [12, 3]),
        entry(.write, .auxiliary, "entrer", "ont entré", "sont entrés", "entrer takes être in the passé composé", "Les clients ont entré dans le magasin à neuf heures.", [1]),
        entry(.write, .form, "prendre", "prend", "prennent", "prendre: prennent (present)", "Mes collègues prend le métro le matin.", [6, 1]),
        entry(.write, .agreement, "froid", "froid", "froide", "", "La soupe est froid ce midi.", [5]),
        entry(.listen, .other, "", "À huit heures", "À neuf heures", "", "Le magasin ouvre à quelle heure ?", [2]),
        entry(.listen, .other, "", "", "", "", "On se rejoint devant la pharmacie vers midi.", [1]),
      ]
    }
  }
#endif
