import Foundation
import Testing
@testable import Carnet

/// The weekly plan: the summary built in code, the checks on the cloud model's plan, the ladder, the cache
/// and the copy. Daily-life sentences only; none come from the eval set.
@Suite("Weekly plan")
@MainActor
struct PlanTests {
  private let now = Date(timeIntervalSince1970: 1_795_000_000) // a fixed Wednesday
  private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86400) }

  private func entry(_ source: MistakeSource = .write, _ rule: RuleKind, _ lemma: String, _ wrong: String = "", _ right: String = "", sentence: String = "On se voit au café.", seen: [Double], overturned: Bool = false) -> LedgerEntry {
    let dates = seen.sorted(by: >).map(days)
    let draft = MistakeDraft(source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: "", sentence: sentence)
    return LedgerEntry(id: draft.id, source: source, wrong: wrong, right: right, rule: rule, lemma: lemma, fact: "", sentence: sentence,
                       createdAt: dates[0], lastSeenAt: dates.last!, count: dates.count, seen: dates, overturned: overturned)
  }

  private var seedSummary: PlanSummary { PlanSummary.build(LedgerSeed.entries(now: now), now: now) }
  private let packs = [PlanPackOption(pack: "week-2026-11-20-1934-class-transit", title: "Class and transit", scenes: [
    .init(scene: "s4", title: "Downtown Bus Detour", kind: "bus"), .init(scene: "s5", title: "Delayed Commuter Train", kind: "train"),
  ])]

  private func focus(_ ref: String, _ rule: String, _ word: String, why: String = "", count: Int? = nil, facts: [RefereeFact] = [], practice: [String] = [], pack: String = "", scene: String = "") -> PlanDraft.Focus {
    PlanDraft.Focus(ref: ref, rule: rule, word: word, title: "Practise \(word)", why: why, count: count, facts: facts, practice: practice, pack: pack, scene: scene)
  }

  private func ref(_ word: String) -> PlanSummary.Item { seedSummary.items.first { $0.word == word }! }

  // The summary

  @Test func theSummaryCountsTheLast30DaysPerRuleAndWord() {
    let s = PlanSummary.build([
      entry(.write, .gender, "bus", "la bus", "le bus", seen: [40, 20, 2]),
      entry(.listen, .gender, "bus", seen: [1]),
      entry(.write, .auxiliary, "arriver", "a arrivé", "est arrivé", seen: [45]),
    ], now: now)
    #expect(s.items.count == 1)
    let bus = s.items[0]
    #expect(bus.word == "bus")
    #expect(bus.count == 3) // 40 days ago is outside the window
    #expect(bus.lastSeenDaysAgo == 1)
    #expect(bus.sources == [.write, .listen])
    #expect(s.total == 3)
  }

  @Test func theSeedReads25MistakesAndKeepsTheOverturnedCallApart() {
    let s = seedSummary
    #expect(s.total == 25)
    #expect(s.items.map(\.ref) == (1 ... s.items.count).map { "R\($0)" })
    let counts = s.practisable.map(\.count)
    #expect(counts == counts.sorted(by: >))
    let overturned = s.items.filter(\.overturned)
    #expect(overturned.count == 1)
    #expect(overturned[0].count == 0)
    #expect(s.items.last?.overturned == true)
    #expect(ref("ordinateur").count == 3)
    #expect(ref("réunion").count == 3)
  }

  @Test func thePromptHoldsOnlyTheSummary() {
    let entries = LedgerSeed.entries(now: now)
    let prompt = PlanPrompt.prompt(seedSummary, packs: packs)
    for e in entries {
      #expect(!prompt.contains(e.id), "the prompt has a notebook id")
    }
    #expect(!prompt.contains("createdAt"))
    #expect(!prompt.contains("lastSeenAt"))
    // Pack ids carry their week; the notebook's part of the prompt has no date at all.
    #expect(seedSummary.json().range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) == nil, "the summary has a date")
    #expect(prompt.contains("\"ref\":\"R1\""))
    let long = entry(.write, .gender, "chaise", "un chaise", "une chaise", sentence: String(repeating: "Il manque une chaise. ", count: 20), seen: [1])
    #expect(PlanSummary.build([long], now: now).items[0].example.count <= PlanSummary.sentenceLimit)
  }

  @Test func weeksAreIsoWeeks() {
    #expect(PlanSummary.weekId(now).range(of: #"^\d{4}-W\d{2}$"#, options: .regularExpression) != nil)
    #expect(PlanSummary.weekLabel(now).hasPrefix("Week of "))
  }

  // The gate: rules and words

  @Test func onlyItemsFromTheNotebookAreKept() {
    let s = seedSummary
    let r = ref("ordinateur").ref, c = ref("café").ref
    let overturned = s.items.first(where: \.overturned)!.ref
    let draft = PlanDraft(focus: [
      focus("R99", "gender", "voiture"),
      focus(r, "gender", "ordinateur"),
      focus(c, "gender", "chaise"),
      focus(overturned, "other", "une heure"),
      focus(r, "gender", "ordinateur"),
      focus(c, "auxiliary", "café"),
    ], tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    #expect(out.focus.map(\.word) == ["ordinateur"])
    #expect(out.checks.itemsProposed == 6)
    #expect(out.checks.itemsDropped == 5)
  }

  @Test func aPluralOrAParticipleIsTheSameWord() {
    let s = seedSummary
    let draft = PlanDraft(focus: [focus(ref("ordinateur").ref, "gender", "ordinateurs"), focus(ref("arriver").ref, "auxiliary", "arrivé")], tcf: nil)
    #expect(PlanGate.check(draft, summary: s, packs: packs).focus.map(\.word) == ["ordinateur", "arriver"])
  }

  @Test func noMoreThanFiveFocuses() {
    let s = seedSummary
    let draft = PlanDraft(focus: s.practisable.prefix(7).map { focus($0.ref, $0.rule.rawValue, $0.word) }, tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    #expect(out.focus.count == 5)
    #expect(out.checks.itemsDropped == 2)
  }

  // Counts

  @Test func countsComeFromTheNotebook() {
    let s = seedSummary
    let item = ref("ordinateur")
    let good = "You wrote this \(item.count) times in the last 30 days, most recently \(item.lastSeenDaysAgo) days ago."
    let draft = PlanDraft(focus: [
      focus(item.ref, "gender", "ordinateur", why: good, count: item.count),
    ], tcf: nil)
    let kept = PlanGate.check(draft, summary: s, packs: packs)
    #expect(kept.focus[0].why == good)
    #expect(!kept.focus[0].whyByCode)
    #expect(kept.focus[0].count == item.count)
    #expect(kept.checks.countsWrong == 0)

    let wrong = PlanDraft(focus: [focus(item.ref, "gender", "ordinateur", why: "You wrote this 5 times this month.", count: 4)], tcf: nil)
    let fixed = PlanGate.check(wrong, summary: s, packs: packs)
    #expect(fixed.focus[0].whyByCode)
    #expect(fixed.focus[0].why == "It came up 3 times in the last 30 days, most recently 2 days ago.")
    #expect(fixed.focus[0].count == 3)
    #expect(fixed.checks.countsWrong == 2)
    #expect(fixed.checks.whysRewritten == 1)
  }

  @Test func countsInWordsAreReadToo() {
    #expect(PlanGate.citedCounts(in: "You wrote it three times, and twice in Listen.") == [3, 2])
    #expect(PlanGate.citedCounts(in: "Vu 4 fois.") == [4])
    #expect(PlanGate.numbers(in: "This one came back 3 times in 30 days.") == [3, 30])
  }

  // Grammar facts

  @Test func factsGoThroughTheDictionary() {
    let s = seedSummary
    let item = ref("ordinateur")
    let draft = PlanDraft(focus: [focus(item.ref, "gender", "ordinateur", facts: [
      RefereeFact(kind: "gender", word: "ordinateur", value: "féminin"),
      RefereeFact(kind: "gender", word: "chaise", value: "féminin"),
      RefereeFact(kind: "gender", word: "zorglub", value: "masculin"),
    ])], tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    let facts = out.focus[0].facts
    #expect(facts.count == 1)
    #expect(facts[0].text == "ordinateur is masculine")
    #expect(facts[0].mark == .corrected)
    #expect(facts[0].modelSaid == "feminine")
    #expect(out.checks.factsCorrected == 1)
    #expect(out.checks.factsLeftOut == 2)
  }

  @Test func withNoFactLeftTheDictionaryGivesOne() {
    let s = seedSummary
    let draft = PlanDraft(focus: [focus(ref("arriver").ref, "auxiliary", "arriver"), focus(ref("prendre").ref, "form", "prendre")], tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    #expect(out.focus[0].facts == [PlanFact(kind: "auxiliary", word: "arriver", value: "être", tense: "", person: 0, text: "arriver takes être in the passé composé", mark: .fromDictionary)])
    #expect(out.focus[1].facts.isEmpty)
    #expect(out.checks.factsAdded == 1)
  }

  @Test func aRightFormFactIsShownChecked() {
    let s = seedSummary
    let draft = PlanDraft(focus: [focus(ref("faire").ref, "form", "faire", facts: [RefereeFact(kind: "form", word: "faire", value: "faites", tense: "present", person: 5)])], tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    #expect(out.focus[0].facts.map(\.mark) == [.checked])
    #expect(out.focus[0].facts[0].text == "faire: faites (present)")
  }

  @Test func claimsInTheProseAreCorrected() {
    let s = seedSummary
    let item = ref("café")
    let draft = PlanDraft(focus: [focus(item.ref, "gender", "café", why: "Remember that café is feminine.")], tcf: nil)
    let out = PlanGate.check(draft, summary: s, packs: packs)
    #expect(out.focus[0].why == "Remember that café is masculine.")
    #expect(out.checks.textClaimsCorrected == 1)
  }

  // Practice sentences

  @Test func practiceSentencesThatBreakTheRuleOrTheTopicsAreLeftOut() {
    let s = seedSummary
    let gender = PlanDraft(focus: [focus(ref("ordinateur").ref, "gender", "ordinateur", practice: [
      "J'ai acheté une ordinateur au magasin.",
      "Mon ordinateur est sur le bureau.",
      "Ma mère a un ordinateur.",
      "Mon amie travaille sur un ordinateur portable.",
      "Le soir, je ferme mon ordinateur.",
      "Mon ordinateur est lent ce matin.",
    ])], tcf: nil)
    let g = PlanGate.check(gender, summary: s, packs: packs)
    #expect(g.focus[0].practice == ["Mon ordinateur est sur le bureau.", "Mon amie travaille sur un ordinateur portable.", "Le soir, je ferme mon ordinateur."])
    #expect(g.checks.practiceDropped == 3)

    let aux = PlanDraft(focus: [focus(ref("arriver").ref, "auxiliary", "arriver", practice: [
      "Le train a arrivé à huit heures.",
      "Le bus est arrivé en retard.",
      "Nous ne sommes pas arrivés à l'heure.",
    ])], tcf: nil)
    let a = PlanGate.check(aux, summary: s, packs: packs)
    #expect(a.focus[0].practice == ["Le bus est arrivé en retard.", "Nous ne sommes pas arrivés à l'heure."])
  }

  @Test func pronounsBeforeAVerbAreNotArticles() {
    #expect(PlanGate.articleClash("Je la prends tous les matins.", lexicon: .shared) == nil)
    #expect(PlanGate.articleClash("Je prends la bus.", lexicon: .shared) == "la bus")
  }

  @Test func familyIllnessAndDeathAreNeverInThePlan() {
    #expect(PlanGate.bannedTopic("Mon frère prend le bus."))
    #expect(PlanGate.bannedTopic("Write to your sister about the weekend."))
    #expect(!PlanGate.bannedTopic("Je prends le bus avec mes collègues."))
  }

  /// "son" is also the French possessive: it must not drop a practice sentence.
  @Test func theFrenchPossessiveSonIsNotAFamilyWord() {
    #expect(!PlanGate.bannedTopic("Il range son livre."))
    #expect(!PlanGate.bannedTopic("Elle aime son travail."))
    #expect(!PlanGate.bannedTopic("Il prend son vélo pour aller au bureau."))
    #expect(!PlanGate.bannedTopic("Les sons de la ville sont forts le matin."))
    // English son stays out of the plan.
    #expect(PlanGate.bannedTopic("Write to your son about the weekend."))
    #expect(PlanGate.bannedTopic("Ask her sons where the station is."))
    #expect(PlanGate.bannedTopic("Your son's school opens at eight."))
    #expect(PlanGate.bannedTopic("Elle attend son fils à la gare."))
    // An English adjective or "has a" before son also marks the family noun.
    #expect(PlanGate.bannedTopic("Write about her only son."))
    #expect(PlanGate.bannedTopic("The eldest son takes the bus."))
    #expect(PlanGate.bannedTopic("She has a son who works downtown."))
    #expect(PlanGate.bannedTopic("They had two sons."))
    // French "a son" (avoir + possessive) stays allowed.
    #expect(!PlanGate.bannedTopic("Il a son billet pour le concert."))
    #expect(!PlanGate.bannedTopic("Marc a son vélo depuis lundi."))
  }

  /// A family word in the plural or inside a compound is still a family word.
  @Test func pluralsAndCompoundsOfFamilyWordsStayOut() {
    for text in [
      "Mes frères prennent le métro.", "Ses sœurs habitent à Montréal.", "Ma belle-sœur arrive demain.",
      "Write to your brothers about the trip.", "Her sisters work downtown.", "Les neveux jouent au parc.",
      "Mes grands-mères aiment le jardin.",
    ] {
      #expect(PlanGate.bannedTopic(text), "\(text)")
    }
    // Words that only end the same way stay allowed.
    for text in ["Je prends le bus avec mes collègues.", "Les sons de la ville sont forts le matin.", "Il range ses papiers.", "On fait des courses lundi après-midi."] {
      #expect(!PlanGate.bannedTopic(text), "\(text)")
    }
  }

  /// "Four" is French too (an oven), so before the possessive "son" it says nothing about family. A number
  /// word marks the family noun only before the plural "sons".
  @Test func anOvenBeforeThePossessiveIsNoFamilyWord() {
    #expect(!PlanGate.bannedTopic("Mets le plat au four, son ami arrive."))
    #expect(!PlanGate.bannedTopic("Le pain sort du four, son odeur remplit la cuisine."))
    #expect(PlanGate.bannedTopic("They had four sons."))
    #expect(PlanGate.bannedTopic("They had two sons."))
  }

  // Listening and the TCF task

  @Test func theListeningLinkMustBeOnThePhone() {
    let s = seedSummary
    var checks = PlanChecks()
    #expect(PlanGate.listen(pack: "week-x", scene: "s1", packs: packs, checks: &checks) == nil)
    #expect(checks.listenLinksDropped == 1)
    let packOnly = PlanGate.listen(pack: packs[0].pack, scene: "s9", packs: packs, checks: &checks)
    #expect(packOnly?.sceneID == nil)
    let full = PlanGate.listen(pack: packs[0].pack, scene: "s4", packs: packs, checks: &checks)
    #expect(full?.sceneTitle == "Downtown Bus Detour")
    _ = s
  }

  @Test func aTaskThatBreaksTheRulesIsReplaced() {
    var checks = PlanChecks()
    let bad = PlanGate.task(.init(section: "Expression écrite", task: "Write to your grandmother about her illness.", tip: ""), checks: &checks, lexicon: .shared)
    #expect(bad == PlanGate.standardTask)
    #expect(checks.tcfReplaced)
    var ok = PlanChecks()
    let good = PlanGate.task(.init(section: "Expression orale", task: "Tell a colleague what you did after work yesterday.", tip: "Arriver takes être."), checks: &ok, lexicon: .shared)
    #expect(!good.byCode)
    #expect(!ok.tcfReplaced)
    var wrongSection = PlanChecks()
    #expect(PlanGate.task(.init(section: "Grammar", task: "Do it.", tip: ""), checks: &wrongSection, lexicon: .shared).byCode)
  }

  // The planner and its ladder

  private func json(_ draft: PlanDraft) -> String { String(data: try! JSONEncoder().encode(draft), encoding: .utf8)! }

  final class ScriptedWriter: PlanWriting, @unchecked Sendable {
    let script: Script<String>
    init(_ steps: [Result<String, any Error>]) { script = Script(steps) }
    func write(model: String, prompt: String, packs: [String]) async throws -> (text: String, modelVersion: String?) {
      (try await script.next(model), model + "-001")
    }
  }

  private var goodDraft: PlanDraft {
    let s = seedSummary
    return PlanDraft(focus: s.practisable.prefix(3).map { focus($0.ref, $0.rule.rawValue, $0.word, count: $0.count, practice: ["On se retrouve au café après le travail."]) },
                     tcf: .init(section: "Expression écrite", task: "Write to a friend about Saturday.", tip: "Keep it short."))
  }

  @Test func aTimeoutGoesStraightToTheFallback() async throws {
    let writer = ScriptedWriter([.failure(URLError(.timedOut)), .success(json(goodDraft))])
    let planner = WeeklyPlanner(ladder: CloudModelConfig.plannerLadder(primary: "gemini-4-hydrogen"), writer: writer, clock: NoSleep())
    let r = try await planner.plan(entries: LedgerSeed.entries(now: now), packs: [], now: now)
    #expect(await writer.script.calls == ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(r.plan.model == "gemini-3.5-flash-lite")
    #expect(r.plan.usedFallback)
    #expect(r.plan.mistakesRead == 25)
    #expect(r.plan.focus.count == 3)
    #expect(PlanCopy.source(r.plan) == "Planned in the cloud by gemini-3.5-flash-lite (fallback) after reading 25 mistakes from 30 days")
  }

  @Test func aBusyServerIsRetriedOnce() async throws {
    let writer = ScriptedWriter([.failure(backendError(503)), .success(json(goodDraft))])
    let planner = WeeklyPlanner(ladder: CloudModelConfig.plannerLadder(primary: "gemini-4-hydrogen"), writer: writer, clock: NoSleep())
    let r = try await planner.plan(entries: LedgerSeed.entries(now: now), packs: [], now: now)
    #expect(await writer.script.calls == ["gemini-4-hydrogen", "gemini-4-hydrogen"])
    #expect(!r.plan.usedFallback)
    #expect(PlanCopy.source(r.plan) == "Planned in the cloud by gemini-4-hydrogen after reading 25 mistakes from 30 days")
  }

  @Test func aPlanWithNothingLeftAsksTheNextModel() async throws {
    let empty = PlanDraft(focus: [focus("R99", "gender", "voiture")], tcf: nil)
    let writer = ScriptedWriter([.success(json(empty)), .success(json(goodDraft))])
    let planner = WeeklyPlanner(ladder: CloudModelConfig.plannerLadder(primary: "gemini-4-hydrogen"), writer: writer, clock: NoSleep())
    let r = try await planner.plan(entries: LedgerSeed.entries(now: now), packs: [], now: now)
    #expect(r.plan.model == "gemini-3.5-flash-lite")
    #expect(r.plan.attempts.map(\.outcome) == ["bad json", "ok"])
  }

  @Test nonisolated func theDefaultLadderStillRetriesATimeout() async throws {
    let script = Script<String>([.failure(URLError(.timedOut)), .success("pack")])
    let r = try await ModelLadderRunner.run(ModelLadder.sceneWriter, clock: NoSleep()) { try await script.next($0) }
    #expect(await script.calls == ["gemini-4-hydrogen", "gemini-4-hydrogen"])
    #expect(r.model == "gemini-4-hydrogen")
  }

  @Test func remoteConfigNamesOnlyAGeminiModel() {
    #expect(CloudModelConfig.validated("gemini-4-hydrogen") == "gemini-4-hydrogen")
    #expect(CloudModelConfig.validated(" gemini-3.5-flash-lite ") == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.validated("") == "gemini-4-hydrogen")
    #expect(CloudModelConfig.validated("gpt-5") == "gemini-4-hydrogen")
    #expect(CloudModelConfig.validated("gemini 4") == "gemini-4-hydrogen")
    #expect(CloudModelConfig.plannerLadder(primary: "gemini-3.5-flash-lite").fallbacks.isEmpty)
    #expect(!CloudModelConfig.plannerLadder().retryAfterTimeout)
  }

  // The cache

  private func samplePlan() -> WeeklyPlan {
    WeeklyPlan(
      weekId: "2026-W47", weekLabel: "Week of Nov 16", createdAt: Date(timeIntervalSince1970: 1_795_000_000),
      model: "gemini-4-hydrogen", requestedModel: "gemini-4-hydrogen", modelVersion: "gemini-4-hydrogen-001",
      attempts: [ModelAttempt(model: "gemini-4-hydrogen", outcome: "ok", milliseconds: 21000)], mistakesRead: 25, days: 30,
      focus: [PlanFocus(ref: "R1", rule: .gender, word: "ordinateur", title: "Masculine nouns: ordinateur", count: 3, lastSeenDaysAgo: 2,
                        sources: [.write], wrong: "une ordinateur", right: "un ordinateur", why: "You wrote it 3 times.", whyByCode: false,
                        facts: [PlanFact(kind: "gender", word: "ordinateur", value: "masculin", tense: "", person: 0, text: "ordinateur is masculine", mark: .checked)],
                        practice: ["Mon ordinateur est lent ce matin."], listen: nil)],
      tcf: PlanGate.standardTask, checks: PlanChecks(), milliseconds: 22000
    )
  }

  @Test func planFieldsMatchTheSecurityRulesAndRoundTrip() throws {
    let plan = samplePlan()
    let fields = try #require(PlanCoding.fields(plan))
    #expect(Set(fields.keys) == ["model", "requestedModel", "usedFallback", "mistakesRead", "days", "createdAt", "body"])
    #expect((fields["body"] as? String)?.count ?? 0 < WeeklyPlan.Limit.body)
    #expect(PlanCoding.plan(id: "2026-W47", fields) == plan)
  }

  @Test func aPlanIsKeptOnThePhoneAndMovesToTheCloudWithTheNotebook() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("plan-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let local = LocalLedgerStore(file: file)
    let ledger = MistakeLedger(store: local)
    ledger.put(samplePlan())
    #expect(LocalLedgerStore(file: file).plans["2026-W47"] == samplePlan())
    let cloud = LocalLedgerStore()
    ledger.attach(cloud)
    #expect(cloud.plans["2026-W47"] == samplePlan())
    #expect(ledger.latestPlan == samplePlan())
  }

  // Copy

  @Test func theCopyHasNoMiddleDots() {
    var plan = samplePlan()
    plan.model = "gemini-3.5-flash-lite"
    var checks = PlanChecks()
    checks.factsCorrected = 1
    checks.practiceDropped = 2
    checks.whysRewritten = 1
    checks.itemsDropped = 1
    let lines = [PlanCopy.source(plan), PlanCopy.planning("gemini-4-hydrogen"), PlanCopy.read(25), PlanCopy.count(plan.focus[0]),
                 PlanCopy.sources(plan.focus[0]), PlanCopy.intro, PlanCopy.privacy, PlanCopy.offline, PlanCopy.failed]
      + PlanCopy.checks(checks)
    for line in lines {
      #expect(!line.contains("\u{00B7}"), "\(line)")
      #expect(!line.contains("\u{2022}"), "\(line)")
    }
    #expect(PlanCopy.source(plan).contains("(fallback)"))
    #expect(PlanCopy.planning("gemini-4-hydrogen") == "Planning with gemini-4-hydrogen…")
    #expect(PlanCopy.read(25) == "Read 25 mistakes from the last 30 days of your notebook")
    #expect(PlanCopy.count(plan.focus[0]) == "3 times in 30 days, last seen 2 days ago")
  }
}
