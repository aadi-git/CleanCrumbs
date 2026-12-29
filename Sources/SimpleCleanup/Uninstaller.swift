import SwiftUI
import AppKit

struct AppItem: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let name, bundleID: String
}

struct Related: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let size: Int64
    let exact: Bool
}

enum Apps {
    static func installed() -> [AppItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var result: [AppItem] = []
        for root in ["/Applications", home + "/Applications"] {
            let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil,
                                                        options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = walker?.nextObject() as? URL {
                guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier,
                      !id.hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier else { continue }
                result.append(AppItem(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func related(to app: AppItem, all: [AppItem]) -> [Related] {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let id = app.bundleID.lowercased(), name = app.name.lowercased()
        let others = all.map { $0.bundleID.lowercased() }.filter { $0.hasPrefix(id + ".") }
        var found: [Related] = []
        func add(_ url: URL, exact: Bool) { found.append(Related(url: url, size: Finder.size(url), exact: exact)) }

        for place in Finder.places {
            let dir = library.appendingPathComponent(place)
            for child in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
                let file = child.lastPathComponent.lowercased()
                let key = (Finder.bundleID(child.lastPathComponent) ?? child.lastPathComponent).lowercased()
                if others.contains(where: { key == $0 || key.hasPrefix($0 + ".") }) { continue }
                if key == id || key.hasPrefix(id + ".") { add(child, exact: true) }
                else if file == name { add(child, exact: false) }
            }
            let words = app.name.split(separator: " ", maxSplits: 1).map(String.init)
            if words.count == 2 {
                let nested = dir.appendingPathComponent(words[0]).appendingPathComponent(words[1])
                if fm.fileExists(atPath: nested.path) { add(nested, exact: false) }
            }
        }
        return found.sorted { $0.size > $1.size }
    }
}

@MainActor
final class UninstallModel: ObservableObject {
    @Published var apps: [AppItem] = []
    @Published var chosen: AppItem?
    @Published var related: [Related] = []
    @Published var ticked = Set<URL>()
    @Published var search = ""
    @Published var busy = false
    @Published var confirming = false
    @Published var message = ""

    init() { reload() }

    func reload() { Task { apps = await Task.detached { Apps.installed() }.value } }

    func choose(_ app: AppItem) {
        chosen = app; related = []; ticked = []; message = ""; busy = true
        let all = apps
        Task {
            let result = await Task.detached { Apps.related(to: app, all: all) }.value
            guard chosen?.url == app.url else { return }
            related = result
            ticked = Set(result.filter(\.exact).map(\.url))
            busy = false
        }
    }

    func drop(_ urls: [URL]) -> Bool {
        guard let url = urls.first(where: { $0.pathExtension == "app" }),
              let id = Bundle(url: url)?.bundleIdentifier, !id.hasPrefix("com.apple."),
              id != Bundle.main.bundleIdentifier, !url.path.hasPrefix("/System/") else {
            message = "Drop a third-party app. Apple apps and this app cannot be removed."
            return false
        }
        choose(AppItem(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id))
        return true
    }

    private func trashApp(_ url: URL) throws {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            let path = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            var failure: NSDictionary?
            let script = NSAppleScript(source: "tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)")
            script?.executeAndReturnError(&failure)
            if FileManager.default.fileExists(atPath: url.path) {
                let reason = failure?[NSAppleScript.errorMessage] as? String ?? error.localizedDescription
                throw NSError(domain: "SimpleCleanup", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
            }
        }
    }

    func uninstall() {
        guard let app = chosen else { return }
        if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == app.bundleID }) {
            message = "Quit \(app.name) first, then try again."; return
        }
        do {
            try trashApp(app.url)
            Scanner.log("trashed \(app.url.path)")
        } catch {
            Scanner.log("failed \(app.url.path): \(error.localizedDescription)")
            message = "Could not remove the app, so nothing else was touched: \(error.localizedDescription)"; return
        }
        var failed: [String] = []
        for item in related where ticked.contains(item.url) {
            do {
                guard Scanner.canTrash(item.url) else { failed.append("\(item.url.lastPathComponent) is protected"); continue }
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                Scanner.log("trashed \(item.url.path)")
            } catch {
                failed.append("\(item.url.lastPathComponent): \(error.localizedDescription)")
                Scanner.log("failed \(item.url.path): \(error.localizedDescription)")
            }
        }
        message = "Moved \(app.name) to Trash." + (failed.isEmpty ? "" : " Failed: " + failed.joined(separator: "; "))
        chosen = nil; related = []; ticked = []
        apps.removeAll { $0.url == app.url }
    }
}

@MainActor
func copyMenu(_ text: String, _ url: URL) -> some View {
    Group {
        Button("Show in Finder") { reveal([url]) }
        Button("Copy name") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        Button("Search on web") {
            var search = URLComponents(string: "https://www.google.com/search")
            search?.queryItems = [URLQueryItem(name: "q", value: text)]
            if let link = search?.url { NSWorkspace.shared.open(link) }
        }
    }
}

struct UninstallPage: View {
    @StateObject private var model = UninstallModel()
    var shown: [AppItem] {
        model.search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(model.search) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack {
                TextField("Search apps", text: $model.search).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(shown) { app in
                            Button { model.choose(app) } label: {
                                HStack {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 28, height: 28)
                                    Text(app.name).lineLimit(1)
                                    Spacer()
                                }
                                .padding(8)
                                .background(model.chosen?.url == app.url ? Color.white.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { copyMenu(app.name, app.url) }
                        }
                    }
                }
            }
            .frame(width: 260)

            VStack(alignment: .leading, spacing: 10) {
                if let app = model.chosen {
                    Text(app.name).font(.title3.bold()).textSelection(.enabled)
                    Text(app.bundleID).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    if model.busy { ProgressView().controlSize(.small) }
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(model.related) { item in
                                HStack {
                                    Toggle("Select", isOn: Binding(get: { model.ticked.contains(item.url) },
                                        set: { if $0 { model.ticked.insert(item.url) } else { model.ticked.remove(item.url) } })).labelsHidden()
                                    VStack(alignment: .leading) {
                                        Text(item.url.path).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                                        if !item.exact { Text("Check: matched by name only").font(.caption2).foregroundStyle(.orange) }
                                    }
                                    Spacer()
                                    Text(bytes(item.size)).font(.caption).monospacedDigit()
                                }
                                .contextMenu { copyMenu(item.url.lastPathComponent, item.url) }
                            }
                        }
                    }
                    Button("Uninstall…") { model.confirming = true }.buttonStyle(Pill()).disabled(model.busy)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 44)).foregroundStyle(.blue)
                        Text("Drag an app here").font(.title3.bold())
                        Text("or choose one from the list").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(style: StrokeStyle(lineWidth: 2, dash: [8])).foregroundStyle(.secondary))
                }
                Text(model.message).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls) }
        .confirmationDialog("Move \(model.chosen?.name ?? "") and \(model.ticked.count) related items to Trash?",
                            isPresented: $model.confirming) {
            Button("Move to Trash", role: .destructive, action: model.uninstall)
        }
    }
}
