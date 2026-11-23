import Observation
import SwiftUI

/// The first-run screens shown over the tabs: onboarding once, and "Try it" whenever it is asked for.
@MainActor
@Observable
final class FirstRun {
  enum Screen: String, Identifiable {
    case onboarding
    case tryIt
    var id: String { rawValue }
  }

  var screen: Screen? {
    didSet { if screen == nil { closed += 1 } }
  }
  /// Counts closes, so views showing the saved goal read it again.
  private(set) var closed = 0
  let state: OnboardingState
  /// `launch()` runs from the tabs' `.task`, which runs again each time the full-screen cover closes.
  @ObservationIgnored private var launched = false

  init(state: OnboardingState = OnboardingState()) {
    self.state = state
  }

  /// At launch: onboarding if it hasn't been seen. Debug builds open "Try it" with `-tryIt`. Only the
  /// first call counts, so closing the cover never opens it again.
  func launch() {
    guard !launched else { return }
    launched = true
    let args = ProcessInfo.processInfo.arguments
    #if DEBUG
      let debug = true
      if args.contains("-tryIt") {
        screen = .tryIt
        return
      }
    #else
      let debug = false
    #endif
    if OnboardingState.shouldShow(isDone: state.isDone, arguments: args, isDebug: debug) { screen = .onboarding }
  }

  func replayOnboarding() { screen = .onboarding }
  func startTryIt() { screen = .tryIt }
}

/// What the full-screen cover shows: onboarding can hand over to "Try it" without closing first.
struct FirstRunCover: View {
  let firstRun: FirstRun
  @State private var showingTryIt: Bool

  init(firstRun: FirstRun, screen: FirstRun.Screen) {
    self.firstRun = firstRun
    _showingTryIt = State(initialValue: screen == .tryIt)
  }

  var body: some View {
    Group {
      if showingTryIt {
        TryItView { firstRun.screen = nil }
          .transition(.opacity)
      } else {
        OnboardingView(state: firstRun.state) { tryIt in
          if tryIt { withAnimation(.easeOut(duration: 0.2)) { showingTryIt = true } } else { firstRun.screen = nil }
        }
      }
    }
    .tint(Theme.ink)
  }
}

/// "New to French? Try it in 60 seconds", on the Write tab's empty state. The last welcome screen
/// offers the same tour as a button.
struct TryItCard: View {
  let start: () -> Void

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        Text(OnboardingCopy.tryIt)
          .displayFont(22, weight: 850, relativeTo: .title3)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        Text(OnboardingCopy.tryItLine)
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
        Button(action: start) {
          Label("Start the tour", systemImage: "play.fill")
            .font(.headline)
        }
        .buttonStyle(OutlinePillStyle())
        .accessibilityIdentifier("tryItStart")
      }
    }
    .accessibilityIdentifier("tryItCard")
  }
}

/// The Write tab's empty-state links: the Try-it card and the way back to the welcome screens.
struct FirstRunLinks: View {
  @Environment(FirstRun.self) private var firstRun: FirstRun?

  var body: some View {
    if let firstRun {
      let _ = firstRun.closed
      VStack(alignment: .leading, spacing: 12) {
        TryItCard { firstRun.startTryIt() }
        Button {
          firstRun.replayOnboarding()
        } label: {
          Label(OnboardingCopy.replayTitle(firstRun.state.goal), systemImage: "info.circle")
            .labelStyle(TightLabelStyle())
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("replayOnboarding")
      }
    }
  }
}

/// "For TCF Canada, aiming at B2" under a header, from the goal picked during onboarding. Code only.
struct GoalLine: View {
  var state = OnboardingState()

  var body: some View {
    if let line = state.goal?.headerLine {
      Text(line)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.muted)
        .accessibilityIdentifier("goalLine")
    }
  }
}
