import SwiftUI
import AppKit

enum Finder {
    static let places = ["Application Support", "Caches", "Preferences", "Containers", "Logs",
                         "Saved Application State", "HTTPStorages", "WebKit", "LaunchAgents", "Application Scripts"]
    static let system: Set<String> = ["addressbook", "accounts", "callhistorydb", "callhistorytransactions", "clouddocs",
        "cloudkit", "crashreporter", "diagnosticreports", "fileprovider", "knowledge", "mobilesync", "syncservices",
        "icloud", "geoservices", "familycircle", "passkit", "dock", "animoji", "networkserviceproxy"]

    static let tools: Set<String> = ["homebrew", "yarn", "typescript", "msplaywright", "msplaywrightgo", "cypress", "java", "node",
        "nodegyp", "npm", "pnpm", "pip", "pypoetry", "gobuild", "go", "cocoapods", "carthage", "gradle", "maven", "deno", "bun",
        "electron", "docker", "virtualenv", "uv", "composer", "rubygems", "cargo", "sentrycli", "prisma", "puppeteer"]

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
        if tools.contains(name) || words.contains(name) { return true }
        return words.contains { $0.count >= 4 && (name.contains($0) || (name.count >= 4 && $0.contains(name))) }
    }

    static func installedApps() -> InstalledApps {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var apps = InstalledApps()
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier { apps.identifiers.insert(id.lowercased()) }
            if let name = app.localizedName { apps.names.insert(name.lowercased()) }
        }
        for root in ["/Applications", "/System/Applications", home + "/Applications", "/Library"] {
            let walker = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            while let url = walker?.nextObject() as? URL {
                guard ["app", "appex", "xpc"].contains(url.pathExtension), let bundle = Bundle(url: url) else { continue }
                if let id = bundle.bundleIdentifier { apps.identifiers.insert(id.lowercased()) }
                apps.names.insert(url.deletingPathExtension().lastPathComponent.lowercased())
                for key in ["CFBundleDisplayName", "CFBundleName"] {
                    if let name = bundle.object(forInfoDictionaryKey: key) as? String { apps.names.insert(name.lowercased()) }
                }
            }
        }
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
        if installed.contains(where: { $0 == id || id.hasPrefix($0 + ".") || $0.hasPrefix(id + ".") }) { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
        return !url.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: url.path)
    }

    static func size(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        func one(_ u: URL) -> Int64 {
            var fresh = u
            fresh.removeAllCachedResourceValues()
            let v = try? fresh.resourceValues(forKeys: keys)
            return v?.isRegularFile == true ? Int64(v?.totalFileAllocatedSize ?? 0) : 0
        }
        var total = one(url)
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let child = walker?.nextObject() as? URL { total += one(child) }
        return total
    }

    static func find(progress: @Sendable (Double) -> Void) -> (items: [Leftover], unreadable: [String]) {
        let fm = FileManager.default
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let installed = installedApps()
        let vendors = Set(installed.identifiers.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })
        var found: [String: Leftover] = [:]
        let known = words(installed)
        var candidates: [(key: String, url: URL, place: String)] = []
        var unreadable: [String] = []
        for place in places {
            let dir = library.appendingPathComponent(place)
            guard fm.fileExists(atPath: dir.path) else { continue }
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                unreadable.append(place); continue
            }
            for child in children {
                guard let id = candidateID(for: child) else { continue }
                let key = id.lowercased()
                if key.hasPrefix("com.apple") || system.contains(key) || installed.names.contains(key)
                    || isInstalled(key, installed.identifiers) { continue }
                if bundleID(id) == nil && belongsToInstalled(key, known) {
                    guard ["google", "microsoft", "adobe", "mozilla", "jetbrains"].contains(key),
                          place == "Application Support" || place == "Caches",
                          let inner = try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
                    for sub in inner where (try? sub.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        let name = sub.lastPathComponent
                        if name.hasPrefix(".") || belongsToInstalled(name, known) { continue }
                        candidates.append((key: key + "/" + name.lowercased(), url: sub, place: place))
                    }
                    continue
                }
                candidates.append((key: key, url: child, place: place))
            }
        }
        for (index, candidate) in candidates.enumerated() {
            var item = found[candidate.key] ?? Leftover(id: candidate.key)
            item.entries.append(Entry(url: candidate.url, size: size(candidate.url), place: candidate.place))
            found[candidate.key] = item
            progress(Double(index + 1) / Double(candidates.count))
        }
        for (key, var item) in found {
            let holdsData = item.entries.contains { $0.place == "Application Support" || $0.place == "Containers" }
            if bundleID(key) == nil { item.note = "Check: matched by folder name only" }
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
                .map { Entry(url: $0.url, size: size($0.url), place: $0.place) }
            return copy
        }.filter { !$0.entries.isEmpty }
    }
}
