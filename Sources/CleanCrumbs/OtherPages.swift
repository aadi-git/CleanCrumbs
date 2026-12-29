import SwiftUI
import AppKit

struct Activity: View {
    @ObservedObject var model: Model
    var body: some View {
        List(Array(model.log.enumerated()), id: \.offset) { Text($0.element).textSelection(.enabled) }
            .onAppear(perform: model.loadLog)
    }
}

struct SettingsPage: View {
    @EnvironmentObject private var updater: AppUpdater

    var body: some View {
        Text("Updates").font(.headline)
        Text("Clean Crumbs checks for updates periodically. Scanning and cleanup stay on this Mac; only update checks and downloads use the network. Updates are never installed silently.")
            .font(.callout).foregroundStyle(.secondary)
        Button("Check for Updates…", action: updater.checkForUpdates)
        Text("Permissions").font(.headline)
        Text("Some folders can only be read with Full Disk Access.")
        Button("Open Full Disk Access settings") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                NSWorkspace.shared.open(url)
            }
        }
        Text("Folders searched in your Library").font(.headline)
        Text(Finder.places.joined(separator: ", ")).foregroundStyle(.secondary)
        Spacer()
    }
}
