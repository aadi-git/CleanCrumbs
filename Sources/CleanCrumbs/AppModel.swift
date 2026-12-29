import SwiftUI
import AppKit

@MainActor
final class Model: ObservableObject {
    @Published var items: [Leftover] = []
    @Published var selection = Set<URL>()
    @Published var category = CleanGroup.all[0]
    @Published var busy = false
    @Published var progress: Double?
    @Published var remaining = ""
    private var started = Date()

    init() { find() }

    func update(_ fraction: Double) {
        guard busy, fraction >= (progress ?? 0) else { return }
        progress = fraction
        let elapsed = Date().timeIntervalSince(started)
        if elapsed > 2 {
            remaining = "about \(Int((elapsed / fraction * (1 - fraction)).rounded(.up))) s left"
        }
    }

    @Published var confirming = false
    @Published var status = "Find data left behind by apps you have removed."
    @Published var page: Page? = .dashboard
    @Published var search = ""
    @Published var focus: String?
    @Published var history = UserDefaults.standard.stringArray(forKey: "scans") ?? []
    @Published var log: [String] = []

    var total: Int64 { items.reduce(0) { $0 + $1.size } }
    var entries: [Entry] { items.flatMap(\.entries).filter { selection.contains($0.url) } }
    var selected: Int64 { entries.reduce(0) { $0 + $1.size } }
    func rows(_ c: CleanGroup) -> [(item: Leftover, entry: Entry)] {
        items.flatMap { item in item.entries.filter { c.places.contains($0.place) }.map { (item: item, entry: $0) } }
            .sorted { $0.entry.size > $1.entry.size }
    }
    func safe(_ c: CleanGroup) -> [URL] {
        rows(c).filter { !$0.entry.uncertain && $0.item.note == "Likely leftover" }.map(\.entry.url)
    }
    func allSafe(_ c: CleanGroup) -> Binding<Bool> {
        Binding(get: { !self.safe(c).isEmpty && self.safe(c).allSatisfy { self.selection.contains($0) } },
                set: { if $0 { self.selection.formUnion(self.safe(c)) } else { self.selection.subtract(self.rows(c).map(\.entry.url)) } })
    }
    var shown: [Leftover] { search.isEmpty ? items : items.filter { $0.id.localizedCaseInsensitiveContains(search) } }

    func checked(_ url: URL) -> Binding<Bool> {
        Binding(get: { self.selection.contains(url) },
                set: { if $0 { self.selection.insert(url) } else { self.selection.remove(url) } })
    }

    func loadLog() {
        let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CleanCrumbs/activity.log")
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        log = text.split(separator: "\n").reversed().map(String.init)
    }

    func find() {
        busy = true; items = []; selection = []; focus = nil; page = .dashboard; status = "Looking…"
        progress = nil; remaining = ""; started = Date()
        Task {
            let result = await Task.detached {
                Finder.find { fraction in Task { @MainActor in self.update(fraction) } }
            }.value
            progress = nil
            items = result.items
            let elapsed = Date().timeIntervalSince(started)
            status = "\(items.count) possible leftovers found in \(String(format: "%.1f", elapsed)) s."
            if !result.unreadable.isEmpty { status += " Could not read: " + result.unreadable.joined(separator: ", ") }
            let line = "\(Date().formatted(date: .abbreviated, time: .shortened)): \(items.count) leftovers, \(bytes(total)), \(String(format: "%.1f", elapsed)) s"
            history = Array(([line] + history).prefix(2))
            UserDefaults.standard.set(history, forKey: "scans")
            busy = false
        }
    }

    func review() {
        page = .cleanup; busy = true; status = "Updating sizes…"
        let current = items
        let ids = Set(items.filter { $0.entries.contains { selection.contains($0.url) } }.map(\.id))
        Task {
            items = await Task.detached { Finder.remeasure(current, ids) }.value
            selection.formIntersection(items.flatMap(\.entries).map(\.url))
            status = "Sizes updated."
            busy = false
        }
    }

    func trash() {
        var failed: [String] = []
        var moved = Set<URL>()
        var freed: Int64 = 0
        for entry in entries {
            let url = entry.url
            do {
                guard Scanner.canTrash(url) else { failed.append("\(url.lastPathComponent) is protected"); continue }
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                moved.insert(url); freed += entry.size; Scanner.log("trashed \(url.path)")
            } catch {
                failed.append("\(url.lastPathComponent): \(error.localizedDescription)")
                Scanner.log("failed \(url.path): \(error.localizedDescription)")
            }
        }
        for i in items.indices { items[i].entries.removeAll { moved.contains($0.url) } }
        items.removeAll { $0.entries.isEmpty }
        selection = []
        status = "Moved \(bytes(freed)) to Trash. Empty Trash to free the space."
        if !failed.isEmpty { status += " Failed: " + failed.joined(separator: "; ") }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", leftovers = "Clean", uninstall = "Uninstall", cleanup = "Cleanup", activity = "Activity", settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self {
        case .dashboard: return "gauge.medium"
        case .leftovers: return "shippingbox"
        case .uninstall: return "xmark.app"
        case .cleanup: return "trash"
        case .activity: return "clock"
        case .settings: return "gearshape"
        }
    }
}
