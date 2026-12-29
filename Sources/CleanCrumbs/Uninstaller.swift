import SwiftUI
import AppKit

struct AppItem: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let name, bundleID: String
}

enum AppProcessMatcher {
    static func matches(bundleIdentifier: String?, executableURL: URL?, app: AppItem) -> Bool {
        guard bundleIdentifier != app.bundleID else { return true }
        guard let executableURL else { return false }
        return executableURL.standardizedFileURL.path
            .hasPrefix(app.url.standardizedFileURL.path + "/")
    }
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
    enum Section: String, CaseIterable, Identifiable {
        case apps = "Apps"
        case cliTools = "CLI tools"
        var id: Self { self }
    }

    @Published var section: Section = .apps
    @Published var apps: [AppItem] = []
    @Published var cliTools: [CLITool] = []
    @Published var cliWarnings: [String] = []
    @Published var chosen: AppItem?
    @Published var chosenCLI: CLITool?
    @Published var related: [Related] = []
    @Published var ticked = Set<URL>()
    @Published var search = ""
    @Published var busy = false
    @Published var confirming = false
    @Published var confirmingCLI = false
    @Published var needsQuit = false
    @Published var isRequestingQuit = false
    @Published var message = ""
    private var quitMonitor: Task<Void, Never>?

    init() { reload() }

    func reload() {
        busy = true
        Task {
            let result = await Task.detached { (Apps.installed(), CLIInventory.discover()) }.value
            apps = result.0
            cliTools = result.1.tools
            cliWarnings = result.1.warnings
            busy = false
        }
    }

    func choose(_ app: AppItem) {
        resetQuitRequest()
        chosen = app; chosenCLI = nil; related = []; ticked = []; message = ""; busy = true
        let all = apps
        Task {
            let result = await Task.detached { Apps.related(to: app, all: all) }.value
            guard chosen?.url == app.url else { return }
            related = result
            ticked = []
            busy = false
        }
    }

    func chooseCLI(_ tool: CLITool) {
        resetQuitRequest()
        chosen = nil
        chosenCLI = tool
        related = []
        ticked = []
        message = ""
    }

    func resetQuitRequest() {
        quitMonitor?.cancel()
        quitMonitor = nil
        needsQuit = false
        isRequestingQuit = false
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
                throw NSError(domain: "CleanCrumbs", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
            }
        }
    }

    func uninstall() {
        guard let app = chosen, !isRequestingQuit else { return }
        if !runningApplications(for: app).isEmpty {
            needsQuit = true
            message = "\(app.name) is still running in the background. Ask it to quit below, or quit it manually before trying again."
            return
        }
        needsQuit = false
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

    func beginUninstall() {
        guard let app = chosen, !isRequestingQuit else { return }
        guard runningApplications(for: app).isEmpty else {
            needsQuit = true
            message = "\(app.name) is still running in the background. Ask it to quit below, or quit it manually."
            return
        }
        needsQuit = false
        confirming = true
    }

    func requestQuit() {
        guard let app = chosen, !isRequestingQuit else { return }
        let running = runningApplications(for: app)
        guard !running.isEmpty else {
            needsQuit = false
            message = "\(app.name) has quit. Select Uninstall… to review and confirm removal."
            return
        }

        needsQuit = false
        isRequestingQuit = true
        message = "Waiting for \(app.name) to quit…"
        quitMonitor = Task { [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, self.chosen?.url == app.url else { return }

            let current = self.runningApplications(for: app)
            if current.isEmpty {
                self.isRequestingQuit = false
                self.quitMonitor = nil
                self.message = "\(app.name) has quit. Select Uninstall… to review and confirm removal."
                return
            }

            var failed = false
            for process in current {
                if !process.terminate() && !process.isTerminated {
                    failed = true
                }
            }
            if failed && !self.runningApplications(for: app).isEmpty {
                self.isRequestingQuit = false
                self.quitMonitor = nil
                self.message = "Could not ask \(app.name) to quit. Select Uninstall… to check again, or quit it manually."
                return
            }

            for _ in 0..<40 {
                do {
                    try await Task.sleep(nanoseconds: 250_000_000)
                } catch is CancellationError {
                    return
                } catch {
                    self.isRequestingQuit = false
                    self.quitMonitor = nil
                    self.message = "Could not check whether \(app.name) quit: \(error.localizedDescription)"
                    return
                }
                guard !Task.isCancelled, self.chosen?.url == app.url else { return }
                if self.runningApplications(for: app).isEmpty {
                    self.isRequestingQuit = false
                    self.quitMonitor = nil
                    self.message = "\(app.name) has quit. Select Uninstall… to review and confirm removal."
                    return
                }
            }

            self.isRequestingQuit = false
            self.quitMonitor = nil
            self.message = "\(app.name) is still running. Select Uninstall… to check again, or quit it manually."
        }
    }

    private func runningApplications(for app: AppItem) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            AppProcessMatcher.matches(bundleIdentifier: $0.bundleIdentifier,
                                      executableURL: $0.executableURL, app: app)
        }
    }

    func uninstallCLI() {
        guard let tool = chosenCLI else { return }
        busy = true
        message = "Removing \(tool.package) with \(tool.manager.title)…"
        Task {
            do {
                try await Task.detached { try CLIInventory.uninstall(tool) }.value
                let result = await Task.detached { CLIInventory.discover() }.value
                cliTools = result.tools
                cliWarnings = result.warnings
                if result.tools.contains(where: { $0.id == tool.id }) {
                    message = "\(tool.manager.title) completed, but \(tool.package) is still listed as installed."
                } else {
                    Scanner.log("uninstalled CLI package \(tool.package) via \(tool.manager.title)")
                    message = "\(tool.package) was removed by \(tool.manager.title). This manager action did not use Trash."
                    chosenCLI = nil
                }
            } catch {
                message = "Could not remove \(tool.package): \(error.localizedDescription)"
                Scanner.log("failed CLI uninstall \(tool.package) via \(tool.manager.title): \(error.localizedDescription)")
            }
            busy = false
        }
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
    }
}

struct UninstallPage: View {
    @StateObject private var model = UninstallModel()
    var shown: [AppItem] {
        model.search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(model.search) }
    }
    var shownCLI: [CLITool] {
        model.search.isEmpty ? model.cliTools : model.cliTools.filter {
            $0.package.localizedCaseInsensitiveContains(model.search)
                || $0.executables.contains { $0.localizedCaseInsensitiveContains(model.search) }
                || $0.manager.title.localizedCaseInsensitiveContains(model.search)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack {
                Picker("Installed software", selection: $model.section) {
                    ForEach(UninstallModel.Section.allCases) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                TextField(model.section == .apps ? "Search apps" : "Search CLI tools", text: $model.search)
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        if model.section == .apps {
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
                        } else {
                            ForEach(shownCLI) { tool in
                                Button { model.chooseCLI(tool) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(tool.package).lineLimit(1)
                                            Spacer()
                                            Text(tool.manager == .unmanaged ? "Unmanaged" : tool.version)
                                                .font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Text("\(tool.manager.title) · \(tool.executables.joined(separator: ", "))")
                                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(model.chosenCLI?.id == tool.id ? Color.white.opacity(0.09) : .clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if model.section == .cliTools {
                    ForEach(model.cliWarnings, id: \.self) { warning in
                        Text(warning).font(.caption2).foregroundStyle(.orange).lineLimit(3)
                    }
                    if model.busy && model.cliTools.isEmpty {
                        ProgressView("Checking package managers…").font(.caption)
                    } else if model.cliTools.isEmpty && model.cliWarnings.isEmpty {
                        Text("No supported CLI tools found. Manual and Go-installed binaries are not managed here.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 260)

            VStack(alignment: .leading, spacing: 10) {
                if let tool = model.chosenCLI {
                    Text(tool.package).font(.title3.bold()).textSelection(.enabled)
                    if tool.manager == .unmanaged {
                        Text("Unmanaged command").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("\(tool.manager.title) · version \(tool.version)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(tool.manager == .unmanaged ? "Command path" : "Package manager"): \(tool.managerPath)")
                        .font(.caption).textSelection(.enabled)
                    if tool.manager != .unmanaged {
                        Text("Package location: \(tool.installLocation)")
                            .font(.caption).textSelection(.enabled)
                    }
                    Text("Executables: \(tool.executables.joined(separator: ", "))")
                        .font(.caption).textSelection(.enabled)
                    if tool.manager == .unmanaged {
                        Text("No package manager could be verified. Clean Crumbs will not remove this command.")
                            .font(.caption).foregroundStyle(.orange)
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Removal command").font(.caption.bold())
                            Text(tool.commandDescription).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                        .card()
                        Text("This runs the package manager as your user. It is not moved to Trash and may not be recoverable from Clean Crumbs.")
                            .font(.caption).foregroundStyle(.orange)
                        Button("Uninstall CLI tool…") { model.confirmingCLI = true }
                            .buttonStyle(Pill()).disabled(model.busy)
                    }
                } else if let app = model.chosen {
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
                                        Text(item.exact ? "Bundle identifier match" : "Name-only match; review carefully")
                                            .font(.caption2).foregroundStyle(item.exact ? Color.secondary : Color.orange)
                                    }
                                    Spacer()
                                    Text(bytes(item.size)).font(.caption).monospacedDigit()
                                }
                                .contextMenu { copyMenu(item.url.lastPathComponent, item.url) }
                            }
                        }
                    }
                    Button("Uninstall…") { model.beginUninstall() }
                        .buttonStyle(Pill()).disabled(model.busy || model.isRequestingQuit)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 44)).foregroundStyle(.blue)
                        Text("Drag an app here").font(.title3.bold())
                        Text("or choose one from the list").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(style: StrokeStyle(lineWidth: 2, dash: [8])).foregroundStyle(.secondary))
                }
                if model.needsQuit, let app = model.chosen {
                    Button("Ask \(app.name) to quit") { model.requestQuit() }
                        .buttonStyle(Pill())
                        .disabled(model.busy || model.isRequestingQuit)
                        .help("Requests a normal quit. Clean Crumbs will not force quit or remove anything.")
                }
                if model.isRequestingQuit, let app = model.chosen {
                    ProgressView("Waiting for \(app.name) to quit…")
                        .controlSize(.small)
                        .font(.caption)
                } else {
                    Text(model.message).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: model.section) { _ in
            model.resetQuitRequest()
            model.chosen = nil
            model.chosenCLI = nil
            model.message = ""
        }
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls) }
        .confirmationDialog("Move \(model.chosen?.name ?? "") and \(model.ticked.count) related items to Trash?",
                            isPresented: $model.confirming) {
            Button("Move to Trash", role: .destructive, action: model.uninstall)
        }
        .confirmationDialog("Run \(model.chosenCLI?.manager.title ?? "") to uninstall \(model.chosenCLI?.package ?? "")?",
                            isPresented: $model.confirmingCLI) {
            Button("Run manager uninstall", role: .destructive, action: model.uninstallCLI)
        } message: {
            Text("\(model.chosenCLI?.commandDescription ?? "")\n\nThis action is not Trash-based. Clean Crumbs will not use sudo.")
        }
    }
}
