import FirebaseCore
import SwiftUI

@main
struct CarnetApp: App {
  init() {
    // App Check before Firebase starts: App Attest in Release builds, the debug provider in Debug builds.
    AppCheckConfig.installProvider()
    // The bundled project, or in Debug builds a second project named with -firebaseConfig.
    FirebaseSetup.configure()
    // Firestore's local cache (and the emulators with -ledgerEmulator), before anything reads it.
    LedgerFirebase.configure()
    if !RunContext.isTesting {
      // The queue listens to the notebook first, so a challenge queued before the app closed resumes.
      _ = ChallengeQueue.shared
      LedgerAccount.shared.start()
      // The planner's first model, from Remote Config (free on Spark); the constant until a fetch works.
      CloudModelConfig.configure()
      #if DEBUG
        LedgerSeed.applyIfRequested(MistakeLedger.shared)
      #endif
    }
    Theme.styleNavigationBars()
  }

  var body: some Scene {
    WindowGroup {
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-autorunKillTest") {
          NavigationStack { KillTestView() }
        } else if PackRun.isRequested {
          PackRunView()
        } else if ChallengeRun.isRequested {
          ChallengeRunView()
        } else if PlanRun.isRequested {
          PlanRunView()
        } else if ThinkingRun.isRequested {
          ThinkingRunView()
        } else if SpeakingRun.isRequested {
          SpeakingRunView()
        } else {
          MainTabs()
        }
      #else
        MainTabs()
      #endif
    }
  }
}

/// Write (check a sentence), Speak (ask the questions, TCF task 2) and Listen (this week's pack).
struct MainTabs: View {
  @State private var tab = UserDefaults.standard.string(forKey: "startTab") ?? "check"
  @State private var firstRun = FirstRun()

  var body: some View {
    TabView(selection: $tab) {
      Tab("Write", systemImage: "pencil.and.list.clipboard", value: "check") { CheckView() }
      Tab("Speak", systemImage: "mic", value: "speak") { SpeakView() }
      Tab("Listen", systemImage: "headphones", value: "listen") { ListenView() }
    }
    // The selected tab is blue ink, like the header band and the main button.
    .tint(Theme.pen)
    // The floating tab bar shrinks while the page scrolls down, so it doesn't sit over what is being read.
    .tabBarMinimizeBehavior(.onScrollDown)
    // Onboarding once, and "Try it" from the Write tab or the last welcome screen.
    .environment(firstRun)
    .fullScreenCover(item: $firstRun.screen) { FirstRunCover(firstRun: firstRun, screen: $0) }
    .task { firstRun.launch() }
    #if DEBUG
      // `-screenShot name` saves the screen (covers and sheets included) to Documents/name.png after
      // `-screenShotDelay` seconds (4 by default), for device runs where no capture tool reaches the screen.
      .task {
        guard let name = UserDefaults.standard.string(forKey: "screenShot") else { return }
        let delay = UserDefaults.standard.double(forKey: "screenShotDelay")
        try? await Task.sleep(for: .seconds(delay > 0 ? delay : 4))
        WhyDebug.capture(name)
      }
    #endif
  }
}
