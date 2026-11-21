import Foundation

/// A TCF Canada speaking task 2 role-play: the learner asks someone questions to get information.
/// The card is in French, as on the exam, with an English line for what to do.
struct SpeakScenario: Identifiable, Equatable, Sendable {
  let id: String
  /// What to do, in English: "Ask about a part-time job at a café".
  let title: String
  /// The exam-style card, in French.
  let card: String
  /// Who the learner is talking to, in English.
  let partner: String
  /// The register the situation calls for: vous with staff and strangers, tu with a classmate.
  let register: Register

  static let all: [SpeakScenario] = [
    SpeakScenario(
      id: "cafe-job",
      title: "Ask about a part-time job at a café",
      card: "Vous voyez une annonce pour un emploi à temps partiel dans un café de votre quartier. Vous posez des questions au gérant : les horaires, le salaire, les tâches, la date de début.",
      partner: "the café manager",
      register: .vous
    ),
    SpeakScenario(
      id: "gym",
      title: "Ask the gym about memberships",
      card: "Vous voulez vous inscrire dans un centre sportif près de chez vous. Vous posez des questions à la personne de l'accueil : les prix, les heures d'ouverture, les cours, les conditions.",
      partner: "the person at the front desk",
      register: .vous
    ),
    SpeakScenario(
      id: "study-group",
      title: "Ask a classmate about the study group",
      card: "Un camarade de votre cours de français organise un groupe d'étude avant l'examen. Vous lui posez des questions : le lieu, le jour, l'heure, ce qu'il faut apporter.",
      partner: "a classmate",
      register: .tu
    ),
    SpeakScenario(
      id: "library",
      title: "Ask the library about a library card",
      card: "Vous voulez une carte de la bibliothèque municipale. Vous posez des questions au bibliothécaire : les documents à apporter, le prix, le nombre de livres, la durée du prêt.",
      partner: "the librarian",
      register: .vous
    ),
    SpeakScenario(
      id: "apartment",
      title: "Ask about an apartment for rent",
      card: "Vous visitez un appartement à louer. Vous posez des questions au propriétaire : le loyer, le chauffage, la date d'entrée, les animaux, le stationnement.",
      partner: "the owner",
      register: .vous
    ),
  ]
}
