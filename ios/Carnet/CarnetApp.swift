import FirebaseAppCheck
import FirebaseCore
import SwiftUI

@main
struct CarnetApp: App {
  init() {
    #if DEBUG
      // Debug builds attest with a registered debug token (set AppCheckDebugToken in the
      // scheme's environment). Release builds use App Attest.
      AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
    #else
      AppCheck.setAppCheckProviderFactory(CarnetAppCheckProviderFactory())
    #endif
    FirebaseApp.configure()
  }

  var body: some Scene {
    WindowGroup {
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-autorunKillTest") {
          NavigationStack { KillTestView() }
        } else {
          MainTabs()
        }
      #else
        MainTabs()
      #endif
    }
  }
}

/// Write (check a sentence) and Listen (this week's pack).
struct MainTabs: View {
  @State private var tab = UserDefaults.standard.string(forKey: "startTab") ?? "check"

  var body: some View {
    TabView(selection: $tab) {
      Tab("Write", systemImage: "pencil.and.list.clipboard", value: "check") { CheckView() }
      // The Listen screens keep the system accent until they get their own design pass.
      Tab("Listen", systemImage: "headphones", value: "listen") { ListenView().tint(.accentColor) }
    }
    // The selected tab takes the red pen, the app's one loud colour.
    .tint(Theme.pen)
  }
}

final class CarnetAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
  func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
    AppAttestProvider(app: app)
  }
}
