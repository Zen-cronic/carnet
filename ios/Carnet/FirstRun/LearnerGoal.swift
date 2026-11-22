import Foundation

/// The exam a learner is preparing for. Used only in code (the plan header, the Speak tab's first
/// role-play); it never goes into a model's prompt.
enum Exam: String, CaseIterable, Identifiable, Sendable {
  case tcfCanada = "tcf-canada"
  case tefCanada = "tef-canada"
  case delf
  case none

  var id: String { rawValue }

  var name: String {
    switch self {
    case .tcfCanada: "TCF Canada"
    case .tefCanada: "TEF Canada"
    case .delf: "DELF"
    case .none: "No exam yet"
    }
  }

  /// One neutral line on what the exam is.
  var line: String {
    switch self {
    case .tcfCanada: "Test de connaissance du français pour le Canada. Accepted by Immigration, Refugees and Citizenship Canada as proof of French."
    case .tefCanada: "Test d'évaluation de français. Also accepted by Immigration, Refugees and Citizenship Canada for immigration and citizenship."
    case .delf: "Diplôme d'études en langue française. A diploma from France's education ministry that doesn't expire."
    case .none: "Just practising. Everything works the same."
    }
  }
}

/// The level the learner is aiming for, on the common European scale the exams report.
enum TargetLevel: String, CaseIterable, Identifiable, Sendable {
  case a2 = "A2"
  case b1 = "B1"
  case b2 = "B2"
  case c1 = "C1"

  var id: String { rawValue }

  var line: String {
    switch self {
    case .a2: "Simple everyday exchanges"
    case .b1: "Most everyday situations on your own"
    case .b2: "Work or study in French"
    case .c1: "Complex topics, with ease"
    }
  }

  /// The Speak tab's first role-play for this level: shorter, more familiar cards first.
  var firstScenarioID: String {
    switch self {
    case .a2: "library"
    case .b1: "gym"
    case .b2: "cafe-job"
    case .c1: "apartment"
    }
  }
}

/// The exam and level picked during onboarding.
struct LearnerGoal: Equatable, Sendable {
  var exam: Exam
  var level: TargetLevel?

  /// "For TCF Canada, aiming at B2", for headers. Nil when there is nothing to say.
  var headerLine: String? {
    switch (exam, level) {
    case (.none, nil): nil
    case let (.none, level?): "Aiming at \(level.rawValue)"
    case (let exam, nil): "For \(exam.name)"
    case let (exam, level?): "For \(exam.name), aiming at \(level.rawValue)"
    }
  }
}

/// Whether onboarding has been seen, and the goal it recorded. Kept in UserDefaults.
struct OnboardingState {
  static let doneKey = "onboarding.done"
  static let examKey = "goal.exam"
  static let levelKey = "goal.level"
  /// The Speak tab keeps its role-play index under this key (`@AppStorage` in SpeakView).
  static let speakScenarioKey = "speakScenario"

  let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  var isDone: Bool { defaults.bool(forKey: Self.doneKey) }

  var goal: LearnerGoal? {
    guard let exam = defaults.string(forKey: Self.examKey).flatMap(Exam.init(rawValue:)) else { return nil }
    return LearnerGoal(exam: exam, level: defaults.string(forKey: Self.levelKey).flatMap(TargetLevel.init(rawValue:)))
  }

  /// Saves the goal and marks onboarding seen. A new level also picks the Speak tab's first role-play.
  func finish(goal: LearnerGoal?) {
    if let goal {
      let levelChanged = self.goal?.level != goal.level
      defaults.set(goal.exam.rawValue, forKey: Self.examKey)
      if let level = goal.level {
        defaults.set(level.rawValue, forKey: Self.levelKey)
        if levelChanged, let index = SpeakScenario.all.firstIndex(where: { $0.id == level.firstScenarioID }) {
          defaults.set(index, forKey: Self.speakScenarioKey)
        }
      } else {
        defaults.removeObject(forKey: Self.levelKey)
      }
    }
    defaults.set(true, forKey: Self.doneKey)
  }

  /// Skipped: seen, nothing recorded.
  func skip() {
    defaults.set(true, forKey: Self.doneKey)
  }

  /// Whether to show onboarding at launch. Debug builds skip it for automated runs (any launch flag),
  /// so screenshot and measurement runs open on the screen they ask for; `-showOnboarding` forces it.
  static func shouldShow(isDone: Bool, arguments: [String], isDebug: Bool) -> Bool {
    if isDebug {
      if arguments.contains("-showOnboarding") { return true }
      let automation = arguments.dropFirst().contains { $0.hasPrefix("-") && !$0.hasPrefix("-NS") && !$0.hasPrefix("-Apple") }
      if automation { return false }
    }
    return !isDone
  }
}

/// The plain-words line about where this iPhone checks French, from Apple's on-device model availability
/// (`SentenceChecker.onDeviceAvailability`). Every line that names Apple Intelligence says what it is.
enum DeviceLine {
  struct Copy: Equatable {
    let headline: String
    let detail: String
    let onDevice: Bool
  }

  static let whatItIs = "Apple Intelligence, the AI model Apple builds into newer iPhones"

  static func copy(for availability: String) -> Copy {
    if availability == "available" {
      return Copy(
        headline: "This iPhone can check your French with no signal",
        detail: "Carnet uses \(whatItIs). It runs on the phone itself, so checking a sentence needs no signal and works in airplane mode. The check itself sends your sentence nowhere.",
        onDevice: true
      )
    }
    let headline = "This iPhone checks your French in the cloud instead"
    let cloud = "Until then, your sentence goes over the internet to Google's Gemini model, so checks need a signal."
    let detail = if availability.contains("appleIntelligenceNotEnabled") {
      "\(whatItIs), is turned off. Turn it on in Settings, Apple Intelligence & Siri, and checks run on the phone with no signal. \(cloud)"
    } else if availability.contains("deviceNotEligible") {
      "This iPhone can't run \(whatItIs) (iPhone 15 Pro and later). So your sentence goes over the internet to Google's Gemini model, and checks need a signal."
    } else if availability.contains("modelNotReady") {
      "\(whatItIs), is still downloading to this iPhone. Keep it on Wi-Fi and charging. \(cloud)"
    } else {
      "\(whatItIs), isn't available on this iPhone right now. \(cloud)"
    }
    return Copy(headline: headline, detail: detail, onDevice: false)
  }

  /// What works with no signal and what needs one, for this iPhone.
  static func offlineLists(onDevice: Bool) -> (offline: [String], online: [String]) {
    var offline = [
      "Listening scenes already on the phone, with their questions",
      "Speak: counting your questions, and the microphone once its French speech model is on the phone",
      "Your mistake notebook",
    ]
    var online = [
      "Making a new listening pack: Gemini writes and voices it",
      "Plan my week: Gemini reads a summary of your notebook",
      "Challenge a correction: it waits, and starts by itself when you're back online",
    ]
    if onDevice {
      offline.insert("Checking your writing, and \"Why?\" on a correction", at: 0)
    } else {
      online.insert("Checking your writing: Gemini, in the cloud", at: 0)
    }
    return (offline, online)
  }
}
