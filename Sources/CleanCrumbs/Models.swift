import SwiftUI
import AppKit

struct Entry: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    var size: Int64
    let place: String
    let matchReason: String
    let uncertain: Bool
}

struct Leftover: Identifiable, Sendable {
    let id: String
    var entries: [Entry] = []
    var note = ""
    var size: Int64 { entries.reduce(0) { $0 + $1.size } }
}

struct InstalledApps {
    var identifiers = Set<String>()
    var names = Set<String>()
    var cliTools: [CLITool] = []
    var cliInventoryWarnings: [String] = []
}

struct CleanGroup: Hashable, Identifiable {
    var id: String { name }
    let name, icon, about: String
    let color: Color
    let places: [String]
    static let all = [
        CleanGroup(name: "User Cache", icon: "clock.arrow.circlepath", about: "Temporary files. Apps usually rebuild them if needed.", color: .orange, places: ["Caches"]),
        CleanGroup(name: "App Data", icon: "externaldrive.fill", about: "May contain documents, profiles and settings. Check before removing.", color: .blue, places: ["Application Support", "Containers", "Application Scripts"]),
        CleanGroup(name: "Logs", icon: "doc.text.fill", about: "Diagnostic records written by apps.", color: .gray, places: ["Logs"]),
        CleanGroup(name: "Preferences", icon: "slider.horizontal.3", about: "Saved settings and window state.", color: .purple, places: ["Preferences", "Saved Application State"]),
        CleanGroup(name: "Web Data", icon: "globe", about: "Web storage and cookies. Removing it may sign you out.", color: .teal, places: ["HTTPStorages", "WebKit"]),
        CleanGroup(name: "Launch Agents", icon: "bolt.fill", about: "Background tasks that start when you log in.", color: .red, places: ["LaunchAgents"])
    ]
}
