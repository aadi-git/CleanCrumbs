import SwiftUI
import AppKit

struct ScanLocation: Identifiable, Hashable {
    let name: String
    let description: String
    var id: String { name }

    static let basicNames: Set<String> = ["Caches", "Logs", "Saved Application State", "Preferences"]
    static let all = [
        ScanLocation(name: "Application Support", description: "App databases, profiles, and other persistent support data; may contain user data."),
        ScanLocation(name: "Caches", description: "Temporary files apps can generally recreate."),
        ScanLocation(name: "Preferences", description: "App settings and preferences."),
        ScanLocation(name: "Containers", description: "Sandboxed app data; may contain user-created data."),
        ScanLocation(name: "Logs", description: "Diagnostic and activity records written by apps."),
        ScanLocation(name: "Saved Application State", description: "Data used to restore app windows and sessions."),
        ScanLocation(name: "HTTPStorages", description: "App-managed web storage; may include session-related data."),
        ScanLocation(name: "WebKit", description: "Data used by apps embedding WebKit; may include website data."),
        ScanLocation(name: "LaunchAgents", description: "Per-user background-service configuration; removing it can affect startup behavior."),
        ScanLocation(name: "Application Scripts", description: "Scripts used by apps for automation.")
    ]
}

enum ScanMode: String, CaseIterable, Identifiable {
    case basic
    case advanced

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var locations: Set<String> {
        switch self {
        case .basic: ScanLocation.basicNames
        case .advanced: Set(ScanLocation.all.map(\.name))
        }
    }

    var description: String {
        switch self {
        case .basic: "A shorter scan of common cache, log, saved-state, and preference locations."
        case .advanced: "All ten locations start selected. Deselect any you want to skip."
        }
    }
}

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
