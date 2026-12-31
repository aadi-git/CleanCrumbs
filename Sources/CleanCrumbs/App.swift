import SwiftUI
import AppKit

@main
struct CleanCrumbsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Clean Crumbs") {
            ContentView()
                .preferredColorScheme(.dark)
                .frame(minWidth: 1080, minHeight: 640)
        }
            .windowStyle(.hiddenTitleBar)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

func reveal(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
