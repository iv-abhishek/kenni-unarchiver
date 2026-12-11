import SwiftUI

@main
struct KenniUnarchiverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = JobStore.shared

    var body: some Scene {
        Window("Kenni Unarchiver", id: "main") {
            ContentView()
                .environmentObject(store)
        }
        .defaultSize(width: 520, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Archive…") { store.showingNewArchive = true }
                    .keyboardShortcut("n")
                Button("Open Archive…") { store.chooseArchives() }
                    .keyboardShortcut("o")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Archives double-clicked in Finder, dropped on the Dock icon or sent via "Open With".
    func application(_ application: NSApplication, open urls: [URL]) {
        JobStore.shared.add(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
