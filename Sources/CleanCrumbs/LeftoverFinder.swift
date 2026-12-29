import SwiftUI
import AppKit

enum Finder {
    static let places = ScanLocation.all.map(\.name)
    static let system: Set<String> = ["addressbook", "accounts", "callhistorydb", "callhistorytransactions", "clouddocs",
        "cloudkit", "crashreporter", "diagnosticreports", "fileprovider", "knowledge", "mobilesync", "syncservices",
        "icloud", "geoservices", "familycircle", "passkit", "dock", "animoji", "networkserviceproxy"]

    static func scanTargets(in library: URL, selectedPlaces: Set<String>,
                            fileManager: FileManager = .default) -> [(place: String, url: URL)] {
        places.filter { selectedPlaces.contains($0) }.compactMap { place in
            let url = library.appendingPathComponent(place)
            return fileManager.fileExists(atPath: url.path) ? (place, url) : nil
        }
    }

    static func simple(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    static func words(_ apps: InstalledApps) -> Set<String> {
        let generic: Set<String> = ["com", "org", "net", "app", "apps", "mac", "macos", "osx", "desktop", "helper", "agent", "client", "plugin", "extension", "service", "browser", "software"]
        var result = Set(apps.names.map(simple))
        for text in apps.identifiers.union(apps.names) {
            for part in text.split(whereSeparator: { ". -_".contains($0) }) where !generic.contains(part.lowercased()) {
                result.insert(simple(String(part)))
            }
        }
        return result.filter { $0.count >= 3 }
    }

    static func belongsToInstalled(_ folder: String, _ words: Set<String>) -> Bool {
        let name = simple(folder)
        if words.contains(name) { return true }
        return words.contains { $0.count >= 4 && (name.contains($0) || (name.count >= 4 && $0.contains(name))) }
    }

    static func installedApps() -> InstalledApps {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var apps = InstalledApps()
        let inventoryGroup = DispatchGroup()
        let inventoryLock = NSLock()
        var cliInventory = (tools: [CLITool](), warnings: [String]())
        inventoryGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let result = CLIInventory.discover()
            inventoryLock.lock()
            cliInventory = result
            inventoryLock.unlock()
            inventoryGroup.leave()
        }
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier { apps.identifiers.insert(id.lowercased()) }
            if let name = app.localizedName { apps.names.insert(name.lowercased()) }
        }
        for root in ["/Applications", "/System/Applications", home + "/Applications", "/Library"] {
            let walker = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey],
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = walker?.nextObject() as? URL {
                guard ["app", "appex", "xpc"].contains(url.pathExtension), let bundle = Bundle(url: url) else { continue }
                if let id = bundle.bundleIdentifier { apps.identifiers.insert(id.lowercased()) }
                apps.names.insert(url.deletingPathExtension().lastPathComponent.lowercased())
                for key in ["CFBundleDisplayName", "CFBundleName"] {
                    if let name = bundle.object(forInfoDictionaryKey: key) as? String { apps.names.insert(name.lowercased()) }
                }
            }
        }
        inventoryGroup.wait()
        inventoryLock.lock()
        apps.cliTools = cliInventory.tools
        apps.cliInventoryWarnings = cliInventory.warnings
        inventoryLock.unlock()
        return apps
    }

    static func bundleID(_ name: String) -> String? {
        var id = name
        for suffix in [".plist", ".savedState", ".binarycookies"] where id.hasSuffix(suffix) { id.removeLast(suffix.count) }
        let pattern = "^(com|org|net|io|app|co|me|dev|ai)\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9._-]+$"
        return id.range(of: pattern, options: .regularExpression) == nil ? nil : id
    }

    static func candidateID(for child: URL) -> String? {
        let name = child.lastPathComponent
        if let id = bundleID(name) { return id }
        guard !name.hasPrefix("."),
              (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
        return name
    }

    static func isInstalled(_ id: String, _ installed: Set<String>) -> Bool {
        if installed.contains(id) { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
        return !url.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: url.path)
    }

    static func cliMatches(_ folder: String, _ tools: [CLITool]) -> [CLITool] {
        let normalized = simple(folder)
        let components = folder.split(whereSeparator: { ".-_/@".contains($0) }).map { simple(String($0)) }
        return tools.filter { tool in
            let packageName = tool.package.split(whereSeparator: { "/.@".contains($0) }).last.map(String.init) ?? tool.package
            let aliases = Set([simple(packageName)] + tool.executables.map(simple))
            return aliases.contains(normalized) || components.contains(where: aliases.contains)
        }
    }

    static func size(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        func one(_ u: URL) -> Int64 {
            let values = try? u.resourceValues(forKeys: keys)
            guard values?.isRegularFile == true else { return 0 }
            return Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        var total = one(url)
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let child = walker?.nextObject() as? URL { total += one(child) }
        return total
    }

    static func find(places selectedPlaces: Set<String>,
                     progress: @Sendable (Double) -> Void) -> (items: [Leftover], unreadable: [String]) {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let installed = installedApps()
        let vendors = Set(installed.identifiers.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })
        var found: [String: Leftover] = [:]
        let known = words(installed)
        var unreadable: [String] = []
        unreadable.append(contentsOf: installed.cliInventoryWarnings.map { "CLI inventory: \($0)" })
        let cliInventoryIncomplete = !installed.cliInventoryWarnings.isEmpty
        var candidates: [(key: String, url: URL, place: String, reason: String, uncertain: Bool)] = []
        for target in scanTargets(in: library, selectedPlaces: selectedPlaces, fileManager: fm) {
            let place = target.place
            let dir = target.url
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                unreadable.append(place); continue
            }
            for child in children {
                guard let id = candidateID(for: child) else { continue }
                let key = id.lowercased()
                if key.hasPrefix("com.apple") || system.contains(key) || installed.names.contains(key)
                    || isInstalled(key, installed.identifiers) { continue }
                let exactCLI = cliMatches(key, installed.cliTools)
                let sharesInstalledVendor = bundleID(id).map {
                    vendors.contains($0.split(separator: ".").prefix(2).joined(separator: "."))
                } ?? false
                if bundleID(id) == nil && belongsToInstalled(key, known) {
                    guard ["google", "microsoft", "adobe", "mozilla", "jetbrains"].contains(key),
                          place == "Application Support" || place == "Caches",
                          let inner = try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
                    for sub in inner where (try? sub.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        let name = sub.lastPathComponent
                        if name.hasPrefix(".") { continue }
                        if installed.names.contains(name.lowercased()) || isInstalled(name.lowercased(), installed.identifiers) { continue }
                        let matches = cliMatches(name, installed.cliTools)
                        let uncertain = belongsToInstalled(name, known) || !matches.isEmpty || cliInventoryIncomplete
                        let reason = matches.isEmpty
                            ? (cliInventoryIncomplete
                                ? "CLI inventory was incomplete; verify whether an installed tool uses this folder."
                                : "Located inside a folder associated with an installed app vendor; verify ownership.")
                            : "Folder name matches an installed CLI tool (\(matches.map { "\($0.package) via \($0.manager.title)" }.joined(separator: ", "))); ownership is uncertain."
                        candidates.append((key: key + "/" + name.lowercased(), url: sub, place: place, reason: reason, uncertain: uncertain))
                    }
                    continue
                }
                if !exactCLI.isEmpty {
                    let owners = exactCLI.map { "\($0.package) via \($0.manager.title)" }.joined(separator: ", ")
                    candidates.append((key: key, url: child, place: place,
                                       reason: "Folder name matches an installed CLI tool (\(owners)); ownership is uncertain.",
                                       uncertain: true))
                } else if cliInventoryIncomplete {
                    candidates.append((key: key, url: child, place: place,
                                       reason: "CLI inventory was incomplete; verify whether an installed tool uses this folder.",
                                       uncertain: true))
                } else if belongsToInstalled(key, known) || sharesInstalledVendor {
                    candidates.append((key: key, url: child, place: place,
                                       reason: sharesInstalledVendor
                                        ? "Folder identifier shares a developer with an installed app; verify ownership."
                                        : "Folder name resembles an installed app or vendor; verify ownership.",
                                       uncertain: true))
                } else {
                    candidates.append((key: key, url: child, place: place,
                                       reason: bundleID(id) == nil ? "No installed app identifier matched this folder." : "App identifier is not present in the installed app inventory.",
                                       uncertain: false))
                }
            }
        }
        var measured: [Int: Int64] = [:]
        var completed = 0
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: candidates.count) { index in
            let size = size(candidates[index].url)
            lock.lock()
            measured[index] = size
            completed += 1
            let fraction = Double(completed) / Double(max(candidates.count, 1))
            lock.unlock()
            progress(fraction)
        }
        for (index, candidate) in candidates.enumerated() {
            var item = found[candidate.key] ?? Leftover(id: candidate.key)
            item.entries.append(Entry(url: candidate.url, size: measured[index, default: 0], place: candidate.place,
                                      matchReason: candidate.reason, uncertain: candidate.uncertain))
            found[candidate.key] = item
        }
        for (key, var item) in found {
            let holdsData = item.entries.contains { $0.place == "Application Support" || $0.place == "Containers" }
            if item.entries.contains(where: \.uncertain) { item.note = "Check: ownership is uncertain" }
            else if bundleID(key) == nil { item.note = "Check: matched by folder name only" }
            else if vendors.contains(key.split(separator: ".").prefix(2).joined(separator: ".")) { item.note = "Check: same developer as an installed app" }
            else { item.note = holdsData ? "Check: may hold your data" : "Likely leftover" }
            found[key] = item
        }
        return (found.values.sorted { $0.size > $1.size }, unreadable)
    }

    static func remeasure(_ items: [Leftover], _ ids: Set<String>) -> [Leftover] {
        items.map { item in
            guard ids.contains(item.id) else { return item }
            var copy = item
            copy.entries = item.entries.filter { FileManager.default.fileExists(atPath: $0.url.path) }
                .map { Entry(url: $0.url, size: size($0.url), place: $0.place,
                             matchReason: $0.matchReason, uncertain: $0.uncertain) }
            return copy
        }.filter { !$0.entries.isEmpty }
    }
}
