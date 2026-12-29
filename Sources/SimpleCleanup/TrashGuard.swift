import Foundation

enum Scanner {
    static func canTrash(_ url: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path.lowercased()
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let path = parent.appendingPathComponent(url.lastPathComponent).path.lowercased()
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        guard let first = parts.first else { return false }
        if [".ssh", ".gnupg", ".trash"].contains(first) { return false }
        if first == "library" {
            if parts.count < 3 { return false }
            if ["keychains", "mail", "messages", "mobile documents", "cloudstorage"].contains(parts[1]) { return false }
        }
        let standard = ["desktop", "documents", "downloads", "movies", "music", "pictures", "applications", "public"]
        return !(parts.count == 1 && standard.contains(first))
    }

    static func log(_ line: String) {
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SimpleCleanup")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("activity.log")
        if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: file) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data("\(Date().ISO8601Format()) \(line)\n".utf8))
    }
}
