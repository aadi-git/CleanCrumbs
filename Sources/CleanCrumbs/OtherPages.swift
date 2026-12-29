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
    @ObservedObject var model: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Updates").font(.headline)
                Text("In-app updates are planned for a future release. For now, download new versions manually from GitHub.")
                    .font(.callout).foregroundStyle(.secondary)
                Link("View Clean Crumbs releases", destination: URL(string: "https://github.com/aadi-git/CleanCrumbs/releases")!)
                Text("Permissions").font(.headline)
                Text("Some folders can only be read with Full Disk Access.")
                Button("Open Full Disk Access settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
                ScanScopePicker(model: model).card()
            }
            .frame(maxWidth: 720, alignment: .leading)
        }
    }
}
