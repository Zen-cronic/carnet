import Foundation
import Testing
@testable import Carnet

@Suite struct OnboardingStateTests {
  private func freshDefaults() -> UserDefaults {
    let name = "onboarding-test-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
  }

  @Test func newInstallShowsOnboardingOnce() {
    let state = OnboardingState(defaults: freshDefaults())
    #expect(!state.isDone)
    #expect(state.goal == nil)
    #expect(OnboardingState.shouldShow(isDone: state.isDone, arguments: ["Carnet"], isDebug: false))
    state.finish(goal: LearnerGoal(exam: .tcfCanada, level: .b2))
    #expect(state.isDone)
    #expect(!OnboardingState.shouldShow(isDone: state.isDone, arguments: ["Carnet"], isDebug: false))
  }

  @Test func skipMarksSeenAndRecordsNothing() {
    let state = OnboardingState(defaults: freshDefaults())
    state.skip()
    #expect(state.isDone)
    #expect(state.goal == nil)
  }

  @Test func goalIsSavedAndReadBack() {
    let defaults = freshDefaults()
    OnboardingState(defaults: defaults).finish(goal: LearnerGoal(exam: .delf, level: .b1))
    let again = OnboardingState(defaults: defaults)
    #expect(again.goal == LearnerGoal(exam: .delf, level: .b1))
    #expect(again.goal?.headerLine == "For DELF, aiming at B1")
    // Replaying and clearing the level keeps the exam.
    again.finish(goal: LearnerGoal(exam: .tefCanada, level: nil))
    #expect(again.goal == LearnerGoal(exam: .tefCanada, level: nil))
    #expect(again.goal?.headerLine == "For TEF Canada")
  }

  @Test func finishingWithoutAPickKeepsAnEarlierGoal() {
    let defaults = freshDefaults()
    let state = OnboardingState(defaults: defaults)
    state.finish(goal: LearnerGoal(exam: .tcfCanada, level: .a2))
    state.finish(goal: nil)
    #expect(state.goal == LearnerGoal(exam: .tcfCanada, level: .a2))
  }

  @Test func levelPicksTheFirstSpeakingRolePlay() {
    let defaults = freshDefaults()
    OnboardingState(defaults: defaults).finish(goal: LearnerGoal(exam: .tcfCanada, level: .a2))
    let index = defaults.integer(forKey: OnboardingState.speakScenarioKey)
    #expect(SpeakScenario.all[index].id == "library")
    // Every level maps to a real role-play.
    for level in TargetLevel.allCases {
      #expect(SpeakScenario.all.contains { $0.id == level.firstScenarioID })
    }
    // A replay with the same level leaves a role-play the learner moved on to.
    defaults.set(3, forKey: OnboardingState.speakScenarioKey)
    OnboardingState(defaults: defaults).finish(goal: LearnerGoal(exam: .tcfCanada, level: .a2))
    #expect(defaults.integer(forKey: OnboardingState.speakScenarioKey) == 3)
  }

  @Test func aLevelPickedWithoutAnExamIsKept() {
    #expect(LearnerGoal.picked(exam: nil, level: nil) == nil)
    #expect(LearnerGoal.picked(exam: .delf, level: nil) == LearnerGoal(exam: .delf, level: nil))
    let levelOnly = LearnerGoal.picked(exam: nil, level: .b2)
    #expect(levelOnly == LearnerGoal(exam: .none, level: .b2))
    #expect(levelOnly?.headerLine == "Aiming at B2")
    let defaults = freshDefaults()
    OnboardingState(defaults: defaults).finish(goal: levelOnly)
    #expect(OnboardingState(defaults: defaults).goal == LearnerGoal(exam: .none, level: .b2))
    #expect(SpeakScenario.all[defaults.integer(forKey: OnboardingState.speakScenarioKey)].id == TargetLevel.b2.firstScenarioID)
  }

  @Test func headerLines() {
    #expect(LearnerGoal(exam: .none, level: nil).headerLine == nil)
    #expect(LearnerGoal(exam: .none, level: .c1).headerLine == "Aiming at C1")
    #expect(LearnerGoal(exam: .tcfCanada, level: .b2).headerLine == "For TCF Canada, aiming at B2")
  }

  @Test func debugRunsWithLaunchFlagsSkipOnboarding() {
    #expect(!OnboardingState.shouldShow(isDone: false, arguments: ["Carnet", "-autoCheck"], isDebug: true))
    #expect(!OnboardingState.shouldShow(isDone: false, arguments: ["Carnet", "-startTab", "speak"], isDebug: true))
    #expect(OnboardingState.shouldShow(isDone: false, arguments: ["Carnet", "-NSDocumentRevisionsDebugMode", "YES"], isDebug: true))
    #expect(OnboardingState.shouldShow(isDone: true, arguments: ["Carnet", "-showOnboarding"], isDebug: true))
    // Release builds ignore launch flags.
    #expect(OnboardingState.shouldShow(isDone: false, arguments: ["Carnet", "-autoCheck"], isDebug: false))
  }

  @Test func everyExamHasANeutralLineWithoutMiddleDots() {
    for exam in Exam.allCases {
      #expect(!exam.line.isEmpty)
      #expect(!exam.line.contains("·"))
    }
    #expect(Exam.tcfCanada.line.contains("Immigration, Refugees and Citizenship Canada"))
  }
}

@Suite struct DeviceLineTests {
  @Test func availableSaysNoSignalNeeded() {
    let copy = DeviceLine.copy(for: "available")
    #expect(copy.onDevice)
    #expect(copy.headline == "Checks work in airplane mode")
    // The details keep the exact claim: the check itself sends the sentence nowhere.
    #expect(copy.detail.contains("works in airplane mode"))
    #expect(copy.detail.contains("The check itself sends your sentence nowhere."))
    #expect(!copy.line.localizedCaseInsensitiveContains("nowhere"))
  }

  @Test(arguments: [
    ("unavailable (appleIntelligenceNotEnabled)", "Settings, Apple Intelligence & Siri"),
    ("unavailable (deviceNotEligible)", "iPhone 15 Pro and later"),
    ("unavailable (modelNotReady)", "still downloading"),
    ("unavailable (somethingNew)", "isn't available on this iPhone right now"),
  ])
  func unavailableSaysCloudAndWhy(availability: String, reason: String) {
    let copy = DeviceLine.copy(for: availability)
    #expect(!copy.onDevice)
    #expect(copy.headline == "Checks need a signal for now")
    #expect(copy.detail.contains(reason))
    #expect(copy.detail.contains("Gemini"))
    // The one line on the screen says why too: Settings, or the cloud model that takes over.
    #expect(copy.line.contains("Settings") || copy.line.contains("Gemini"))
  }

  /// The lay reader stalled on "Apple Intelligence": every line that names it says what it is.
  @Test(arguments: ["available", "unavailable (appleIntelligenceNotEnabled)", "unavailable (deviceNotEligible)", "unavailable (modelNotReady)", "unavailable (x)"])
  func appleIntelligenceIsAlwaysExplained(availability: String) {
    let copy = DeviceLine.copy(for: availability)
    for text in [copy.headline, copy.line, copy.detail] where text.contains("Apple Intelligence") {
      #expect(text.contains(DeviceLine.whatItIs), "\(text)")
    }
    #expect(!copy.headline.contains("Apple Intelligence"))
  }

  @Test func signalLabelsFollowTheDevice() {
    let on = DeviceLine.signalLabels(onDevice: true)
    #expect(on.offline.first == "Checking your French")
    #expect(!on.online.contains("Checking your French"))
    let off = DeviceLine.signalLabels(onDevice: false)
    #expect(off.online.first == "Checking your French")
    #expect(!off.offline.contains("Checking your French"))
    for label in on.offline + on.online + off.offline + off.online {
      #expect(label.split(separator: " ").count <= 4, "\(label)")
    }
  }

  @Test func offlineListFollowsTheDevice() {
    let on = DeviceLine.offlineLists(onDevice: true)
    #expect(on.offline.first?.hasPrefix("Checking your writing") == true)
    #expect(!on.online.contains { $0.hasPrefix("Checking your writing") })
    let off = DeviceLine.offlineLists(onDevice: false)
    #expect(off.online.first?.hasPrefix("Checking your writing") == true)
    #expect(!off.offline.contains { $0.hasPrefix("Checking your writing") })
  }
}

/// The exam and level are used in code only. The measured check must stay byte-identical.
@Suite struct GoalStaysOutOfPromptsTests {
  /// The check's instructions as measured by the kill test (eval/results/2026-11-21-review-fixes-2).
  static let measuredInstructions = """
  You correct French written by a learner. First write the corrected sentence, changing only words \
  that are wrong: noun gender (article or possessive), verb conjugation, past participle agreement, \
  or être/avoir in the passé composé. Keep the learner's tense and meaning. Most sentences have zero, \
  one or two mistakes. Then list each change you made and the grammar facts it relies on.
  """

  @Test func checkInstructionsAreTheSameForEveryGoal() {
    let suite = "goal-prompt-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    // The app's own defaults are written below too: put back what the Simulator or iPhone had before.
    let keys = [OnboardingState.doneKey, OnboardingState.examKey, OnboardingState.levelKey, OnboardingState.speakScenarioKey]
    let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
    defer {
      for (key, value) in zip(keys, saved) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
      }
    }
    let before = [SentenceChecker.Tools.default, .dictionary, .pastMistakes].map { SentenceChecker(route: .onDeviceOnly, tools: $0).instructions }
    #expect(before[0] == Self.measuredInstructions)
    for exam in Exam.allCases {
      for level in TargetLevel.allCases {
        OnboardingState(defaults: defaults).finish(goal: LearnerGoal(exam: exam, level: level))
        OnboardingState().finish(goal: LearnerGoal(exam: exam, level: level))
        let after = [SentenceChecker.Tools.default, .dictionary, .pastMistakes].map { SentenceChecker(route: .onDeviceOnly, tools: $0).instructions }
        #expect(after == before)
        for text in after {
          #expect(!text.contains(exam.name))
          #expect(!text.contains(level.rawValue))
        }
      }
    }
  }

  @Test func noModelCallingCodeReadsTheGoal() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let files = [
      "AI/SentenceChecker.swift", "AI/LexiconTools.swift", "AI/PastMistakes.swift", "AI/CheckResult.swift", "AI/AnswerChecker.swift",
      "Check/CallReviewer.swift", "Check/WhyExplainer.swift",
      "Listening/LineExplainer.swift", "Listening/PackCloud.swift", "Listening/SceneDraft.swift", "Listening/PackBuilder.swift",
      "Plan/PlanDraft.swift", "Plan/WeeklyPlanner.swift", "Plan/PlanSummary.swift",
    ]
    for file in files {
      let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
      for name in ["OnboardingState", "LearnerGoal", "TargetLevel", "goal.exam", "goal.level", "GoalLine", "Exam."] {
        #expect(!text.contains(name), "\(file) mentions \(name)")
      }
    }
  }
}

/// The welcome screens are read in a few seconds: a title of six words or fewer and one short line.
@Suite struct OnboardingCopyTests {
  static func words(_ text: String) -> Int { text.split(whereSeparator: { $0 == " " }).count }

  @Test func titlesAreSixWordsOrFewer() {
    var titles = [OnboardingCopy.welcomeTitle, OnboardingCopy.goalTitle, OnboardingCopy.readyTitle]
    for availability in ["available", "unavailable (appleIntelligenceNotEnabled)", "unavailable (deviceNotEligible)", "unavailable (modelNotReady)", "unavailable (x)"] {
      titles.append(DeviceLine.copy(for: availability).headline)
    }
    for title in titles {
      #expect(Self.words(title) <= 6, "\(title)")
    }
  }

  @Test func linesAreShort() {
    var lines = [OnboardingCopy.welcomeLine, OnboardingCopy.goalLine, OnboardingCopy.readyLine(nil), OnboardingCopy.tryItLine]
    for availability in ["available", "unavailable (appleIntelligenceNotEnabled)", "unavailable (deviceNotEligible)", "unavailable (modelNotReady)", "unavailable (x)"] {
      lines.append(DeviceLine.copy(for: availability).line)
    }
    for line in lines {
      #expect(Self.words(line) <= 13, "\(line)")
    }
  }

  @Test func houseRules() {
    let banned = ["mère", "père", "frère", "sœur", "famille", "mother", "father", "brother", "sister", "family", "Québec", "Quebec"]
    for text in OnboardingCopy.all + [OnboardingCopy.tryItLine, OnboardingCopy.replayTitle(nil)] {
      #expect(!text.contains("·"), "\(text)")
      #expect(!text.contains(";"), "\(text)")
      for word in banned {
        #expect(!text.localizedCaseInsensitiveContains(word), "\(text)")
      }
    }
  }

  @Test func replayLinkNamesTheGoal() {
    #expect(OnboardingCopy.replayTitle(LearnerGoal(exam: .tcfCanada, level: .b2)) == "For TCF Canada, aiming at B2. Change it")
    #expect(OnboardingCopy.replayTitle(nil) == "Pick your exam and see the intro")
  }
}

/// The tab header keeps "Carnet" on one line: from XXXL its actions move to a second row.
@Suite struct CarnetHeaderTests {
  @Test func stacksFromXXXL() {
    #expect(!CarnetHeader.stacks(at: .large))
    #expect(!CarnetHeader.stacks(at: .xxLarge))
    #expect(CarnetHeader.stacks(at: .xxxLarge))
    #expect(CarnetHeader.stacks(at: .accessibility1))
  }
}

@Suite struct TryItContentTests {
  @Test func everyStepHasFrenchAndAGloss() {
    #expect(TryItStep.allCases.count == 5)
    for step in TryItStep.allCases {
      #expect(!step.french.isEmpty)
      #expect(!step.gloss.isEmpty)
      for text in [step.title, step.intro, step.french, step.gloss, step.buttonTitle] {
        #expect(!text.contains("·"))
      }
      // One short line on top of each step: a title of six words or fewer, an intro of twelve or fewer.
      #expect(OnboardingCopyTests.words(step.title) <= 6, "\(step.title)")
      #expect(OnboardingCopyTests.words(step.intro) <= 12, "\(step.intro)")
      #expect(!step.intro.contains(";"))
      #expect(!(step.caption ?? "").contains("·"))
    }
    let whereLines = [TryItWhere.check(onDevice: true), TryItWhere.check(onDevice: false), TryItWhere.challengeBefore,
                      TryItWhere.listen, TryItWhere.speak(onDevice: true), TryItWhere.speak(onDevice: false),
                      TryItWhere.challengePrepared, TryItWhere.wordsPrepared, TryItWhere.wordsNoRepro]
    for line in whereLines {
      #expect(!line.contains("·"), "\(line)")
      #expect(!line.contains(";"), "\(line)")
      #expect(OnboardingCopyTests.words(line) <= 24, "\(line)")
    }
  }

  @Test func daylifeOnly() {
    let banned = ["mère", "père", "frère", "sœur", "grand-mère", "famille", "mort", "décès", "funérailles", "malade", "hôpital", "Québec"]
    for step in TryItStep.allCases {
      for word in banned {
        #expect(!step.french.localizedCaseInsensitiveContains(word))
        #expect(!step.gloss.localizedCaseInsensitiveContains(word))
      }
    }
  }

  @Test func theGenderStepNeedsAFix() {
    // la bus: bus is masculine in the dictionary, so a fix to "le bus" is backed by a fact.
    #expect(Lexicon.shared.lookupNoun("bus")?.gender == "m")
  }

  /// The prepared wrong call for step 3 still reaches the screen as a card the learner can challenge,
  /// and its fact is confirmed (venez is a real form of venir), so only a review can show it's wrong.
  @Test func theChallengeStepShowsAChallengeableCard() {
    let sentence = TryItStep.challenge.french
    let (checked, report) = AnswerChecker.check(TryItContent.challengeAnswer)
    let p = CheckPresentation(input: sentence, checked: checked, report: report)
    #expect(p.cards.count == 1)
    #expect(p.upheld.isEmpty)
    #expect(p.cards.first?.wrong == "viens")
    #expect(p.cards.first?.right == "venez")
  }

  @Test func theListenSceneIsBundled() throws {
    let root = try #require(PackStore.bundledSeedRoot)
    let manifest = root.appendingPathComponent(TryItContent.listenPackID).appendingPathComponent("manifest.json")
    let text = try String(contentsOf: manifest, encoding: .utf8)
    #expect(text.contains(TryItContent.listenLine.french))
  }

  @Test func theSpeakQuestionCountsAsOneVousQuestion() {
    let report = QuestionMeasurer.measure(TryItStep.speak.french)
    #expect(report.questions.count == 1)
    #expect(report.questions.first?.form == .estCeQue)
    #expect(report.questions.first?.register == .vous)
    #expect(SpeakScenario.all.contains { $0.id == TryItContent.speakScenarioID })
  }
}
