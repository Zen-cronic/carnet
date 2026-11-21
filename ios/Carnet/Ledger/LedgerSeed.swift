#if DEBUG
  import Foundation

  /// Debug builds only: `-seedLedger` writes a few weeks of daily-life mistakes (25 sightings, plus one call a
  /// review overturned) through the real store, so screenshots show the notebook, the "seen before" line and
  /// the weekly plan. Ids are the ones the app makes, so a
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
      func entry(_ source: MistakeSource, _ rule: RuleKind, _ lemma: String, _ wrong: String, _ right: String, _ fact: String, _ sentence: String, _ days: [Double], overturned: Bool = false) -> LedgerEntry {
        let seen = days.sorted(by: >).map { ago($0, hour: 2) }
        let draft = MistakeDraft(source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: fact, sentence: sentence)
        return LedgerEntry(
          id: draft.id, source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: fact,
          sentence: sentence, createdAt: seen[0], lastSeenAt: seen[seen.count - 1], count: seen.count,
          seen: seen, overturned: overturned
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
        entry(.write, .gender, "café", "une café", "un café", "café is masculine", "Je prends une café avec mes collègues.", [10, 3]),
        entry(.write, .gender, "réunion", "le réunion", "la réunion", "réunion is feminine", "Le réunion commence à dix heures.", [7, 2, 0.5]),
        entry(.write, .auxiliary, "partir", "a parti", "est parti", "partir takes être in the passé composé", "Mon collègue a parti tôt hier soir.", [15, 6]),
        entry(.write, .auxiliary, "rester", "ont resté", "sont restés", "rester takes être in the passé composé", "Mes amis ont resté au restaurant jusqu'à minuit.", [9]),
        entry(.write, .form, "faire", "faisez", "faites", "faire: faites (present)", "Vous faisez quoi samedi soir ?", [11, 4]),
        entry(.write, .form, "aller", "va", "vais", "aller: vais (present)", "Je va au cinéma après le travail.", [5, 1]),
        entry(.write, .other, "", "l'heure", "une heure", "", "Je suis arrivé à l'heure au bureau ce matin.", [3], overturned: true),
      ]
    }
  }
#endif
