import Testing
@testable import Carnet

/// Which past mistakes the pastMistakes tool returns. None of these sentences come from the eval set.
@Suite("Past mistakes")
struct PastMistakesTests {
  let history = MistakeHistory.seed

  private func ids(_ text: String) -> [String] { history.relevant(to: text).map(\.id) }

  @Test func seedLoads() {
    #expect(history.mistakes.count == 30)
  }

  @Test func wordMatchesComeFirst() {
    // plage and semaine are in the history; "avons passé" is a passé composé, so être/avoir and agreement rules follow.
    #expect(ids("Nous avons passé une semaine à la plage.") == ["h02", "h09", "h13", "h14", "h20"])
  }

  @Test func verbFormsMatchByWord() {
    // arrivée is a form of arriver (h13 auxiliary, h20 agreement).
    #expect(ids("Elle est arrivée en avance.").prefix(2) == ["h13", "h20"])
  }

  @Test func ruleCuesAreCappedPerType() {
    #expect(ids("Ils ont parlé longtemps.") == ["h13", "h14", "h20", "h21"])
    #expect(ids("Si tu veux, on regarde la télé.") == ["h24"])
  }

  @Test func nothingRelevant() {
    #expect(ids("Bonjour tout le monde.").isEmpty)
    #expect(MistakeHistory.describe([]) == "No past mistakes recorded for these words.")
  }

  @Test func toolSetsKeepTheirExportNames() {
    #expect(SentenceChecker.Tools([]).exportName == "tools_off")
    #expect(SentenceChecker.Tools.dictionary.exportName == "tools_on")
    #expect(SentenceChecker.Tools([.pastMistakes, .dictionary]).exportName == "past_mistakes_dict")
    #expect(SentenceChecker(route: .onDeviceOnly, useTools: true).tools == .dictionary)
  }
}
