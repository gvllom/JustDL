import SwiftUI

@main
struct VortexApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 520, minHeight: 700)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .help) {
                Divider()
                Button("Vérifier les mises à jour…") {
                    appDelegate.checkForUpdates(nil)
                }
            }
        }
    }
}
