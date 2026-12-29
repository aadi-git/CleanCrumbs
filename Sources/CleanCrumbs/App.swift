import SwiftUI
import AppKit
import Sparkle

@MainActor
final class AppUpdater: ObservableObject {
    private let controller: SPUStandardUpdaterController

    init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

@main
struct CleanCrumbsApp: App {
    @StateObject private var updater = AppUpdater()

    var body: some Scene {
        WindowGroup("Clean Crumbs") {
            ContentView()
                .environmentObject(updater)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1080, minHeight: 640)
        }
            .windowStyle(.hiddenTitleBar)
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…", action: updater.checkForUpdates)
                }
            }
    }
}

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

func reveal(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
