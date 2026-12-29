import AppKit
import SwiftUI

@main
struct GeneralsLauncherApp: App {
    @NSApplicationDelegateAdaptor(LauncherDelegate.self) private var delegate
    @State private var model = LauncherModel()

    var body: some Scene {
        Window("Generals Launcher", id: "main") {
            LauncherView(model: model)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .help) {
                Button("Setup Guide") { model.isShowingGuide = true }
            }
        }
    }
}

final class LauncherDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
