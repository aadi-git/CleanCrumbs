import SwiftUI
import AppKit

@main
struct CleanCrumbsApp: App {
    var body: some Scene {
        WindowGroup("Clean Crumbs") {
            ContentView()
                .preferredColorScheme(.dark)
                .frame(minWidth: 1080, minHeight: 640)
        }
            .windowStyle(.hiddenTitleBar)
    }
}

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

func reveal(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }
