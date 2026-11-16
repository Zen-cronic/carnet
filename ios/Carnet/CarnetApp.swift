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
          CheckView()
        }
      #else
        CheckView()
      #endif
    }
  }
}

final class CarnetAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
  func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
    AppAttestProvider(app: app)
  }
}
