import Foundation

enum CLIManager: String, CaseIterable, Identifiable, Sendable {
    case homebrew, homebrewCask, npm, pipx, uv, cargo, unmanaged

    var id: String { rawValue }
    var title: String {
        switch self {
        case .homebrew: return "Homebrew formula"
        case .homebrewCask: return "Homebrew cask"
        case .npm: return "npm (global)"
        case .pipx: return "pipx"
        case .uv: return "uv"
        case .cargo: return "Cargo"
        case .unmanaged: return "Unmanaged command"
        }
    }

    func uninstallArguments(for package: String) -> [String] {
        switch self {
        case .homebrew: return ["uninstall", "--formula", package]
        case .homebrewCask: return ["uninstall", "--cask", package]
        case .npm: return ["uninstall", "--global", "--ignore-scripts", package]
        case .pipx: return ["uninstall", package]
        case .uv: return ["tool", "uninstall", package]
        case .cargo: return ["uninstall", package]
        case .unmanaged: return []
        }
    }
}

struct CLITool: Identifiable, Hashable, Sendable {
    let manager: CLIManager
    let package: String
    let version: String
    let executables: [String]
    let installLocation: String
    let managerPath: String

    var id: String { "\(manager.rawValue):\(package):\(managerPath)" }
    var uninstallArguments: [String] { manager.uninstallArguments(for: package) }
    var commandDescription: String {
        ([URL(fileURLWithPath: managerPath).lastPathComponent] + uninstallArguments)
            .map(Self.displayArgument)
            .joined(separator: " ")
    }

    private static func displayArgument(_ argument: String) -> String {
        guard argument.rangeOfCharacter(from: .whitespacesAndNewlines) != nil else { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum CLIInventory {
    private struct Result {
        let output: String
        let error: String
        let status: Int32
    }

    static func discover() -> (tools: [CLITool], warnings: [String]) {
        let lock = NSLock()
        var tools: [CLITool] = []
        var warnings: [String] = []
        DispatchQueue.concurrentPerform(iterations: CLIManager.allCases.count) { index in
            let manager = CLIManager.allCases[index]
            let result = discover(manager)
            lock.lock()
            tools.append(contentsOf: result.tools)
            warnings.append(contentsOf: result.warnings)
            lock.unlock()
        }
        let managedTools = tools
        let managedNames = Set(managedTools.flatMap(\.executables).map(normalizedName))
        tools.append(contentsOf: unmanagedTools(managedNames: managedNames))
        return (
            tools.sorted {
                if $0.package.localizedCaseInsensitiveCompare($1.package) != .orderedSame {
                    return $0.package.localizedCaseInsensitiveCompare($1.package) == .orderedAscending
                }
                return $0.manager.title < $1.manager.title
            },
            warnings.sorted()
        )
    }

    private static func unmanagedTools(managedNames: Set<String>) -> [CLITool] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let pathDirectories = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":").map(String.init)
        let directories = (pathDirectories.filter { $0.hasPrefix(home.path + "/") }
            + ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin"]
            + [".local/bin", ".cargo/bin", ".npm-global/bin", ".deno/bin", "go/bin", "bin"]
                .map { home.appendingPathComponent($0).path })
            .uniqued()
        let managers: Set<String> = ["brew", "npm", "pipx", "uv", "cargo"]
        var seenPaths = Set<String>()
        var tools: [CLITool] = []
        for directory in directories {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: URL(fileURLWithPath: directory, isDirectory: true),
                includingPropertiesForKeys: [.isRegularFileKey]
            ) else { continue }
            for child in children {
                let name = child.lastPathComponent
                let normalized = normalizedName(name)
                guard !name.hasPrefix("."), !managers.contains(normalized),
                      !managedNames.contains(normalized),
                      FileManager.default.isExecutableFile(atPath: child.path),
                      (try? child.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                let resolvedPath = child.resolvingSymlinksInPath().path
                guard seenPaths.insert(resolvedPath).inserted else { continue }
                tools.append(CLITool(
                    manager: .unmanaged,
                    package: name,
                    version: "Unknown",
                    executables: [name],
                    installLocation: child.path,
                    managerPath: child.path
                ))
            }
        }
        return tools.sorted { $0.package.localizedCaseInsensitiveCompare($1.package) == .orderedAscending }
    }

    private static func normalizedName(_ value: String) -> String {
        String(value.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    static func uninstall(_ tool: CLITool) throws {
        guard tool.manager != .unmanaged else {
            throw CLIUninstallError.unsupported(tool.package)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool.managerPath)
        process.arguments = tool.uninstallArguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = processEnvironment(for: tool.managerPath)

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()

        let outputGroup = DispatchGroup()
        var outputData = Data()
        var errorData = Data()
        outputGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outputData = output.fileHandleForReading.readDataToEndOfFile()
            outputGroup.leave()
        }
        outputGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            outputGroup.leave()
        }
        process.waitUntilExit()
        outputGroup.wait()

        guard process.terminationStatus == 0 else {
            let detail = String(data: errorData.isEmpty ? outputData : errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let explanation = detail.flatMap { $0.isEmpty ? nil : $0 }
                ?? "The package manager did not provide an explanation."
            throw CLIUninstallError.failed(
                manager: tool.manager.title,
                status: process.terminationStatus,
                detail: explanation
            )
        }
    }

    static func parseNPM(_ text: String, root: URL) -> [CLITool] {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dependencies = json["dependencies"] as? [String: Any] else { return [] }

        return dependencies.compactMap { package, value in
            guard let details = value as? [String: Any],
                  let version = details["version"] as? String else { return nil }
            let packageURL = package.split(separator: "/").reduce(root) {
                $0.appendingPathComponent(String($1), isDirectory: true)
            }
            let manifestURL = packageURL.appendingPathComponent("package.json")
            guard let manifest = try? Data(contentsOf: manifestURL),
                  let metadata = try? JSONSerialization.jsonObject(with: manifest) as? [String: Any] else { return nil }
            let binaries: [String]
            if let map = metadata["bin"] as? [String: Any] {
                binaries = map.keys.sorted()
            } else if metadata["bin"] is String {
                binaries = [package.split(separator: "/").last.map(String.init) ?? package]
            } else {
                binaries = []
            }
            guard !binaries.isEmpty else { return nil }
            return CLITool(
                manager: .npm,
                package: package,
                version: version,
                executables: binaries,
                installLocation: packageURL.path,
                managerPath: ""
            )
        }
    }

    static func parsePipx(_ data: Data, managerPath: String) -> [CLITool] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let venvs = json["venvs"] as? [String: Any] else { return [] }
        return venvs.compactMap { name, value in
            guard let venv = value as? [String: Any],
                  let metadata = venv["metadata"] as? [String: Any],
                  let main = metadata["main_package"] as? [String: Any],
                  let package = main["package"] as? String,
                  let version = main["package_version"] as? String else { return nil }
            let binaries = (main["apps"] as? [String] ?? []) + (main["apps_of_dependencies"] as? [String] ?? [])
            guard !binaries.isEmpty else { return nil }
            let location = (venv["metadata"] as? [String: Any])?["venv_dir"] as? String
                ?? (main["app_paths"] as? [String])?.first
                .map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? name
            return CLITool(
                manager: .pipx,
                package: package,
                version: version,
                executables: Array(Set(binaries)).sorted(),
                installLocation: location,
                managerPath: managerPath
            )
        }
    }

    static func parseUV(_ text: String, managerPath: String) -> [CLITool] {
        var result: [CLITool] = []
        var package: String?
        var version = ""
        var binaries: [String] = []
        var location = ""

        func appendCurrent() {
            guard let package, !binaries.isEmpty else { return }
            result.append(CLITool(
                manager: .uv,
                package: package,
                version: version,
                executables: binaries,
                installLocation: location.isEmpty ? "uv tool environment" : location,
                managerPath: managerPath
            ))
        }

        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !line.hasPrefix(" ") && !line.hasPrefix("\t"),
               let match = trimmed.range(of: #"^(.+?) v([^\s]+)$"#, options: .regularExpression) {
                appendCurrent()
                let header = String(trimmed[match])
                let parts = header.split(separator: " ")
                if parts.count >= 2 {
                    package = String(parts.dropLast().joined(separator: " "))
                        version = String(parts[parts.count - 1].dropFirst())
                } else {
                    package = nil
                }
                binaries = []
                location = ""
            } else if trimmed.hasPrefix("- "), package != nil {
                binaries.append(String(trimmed.dropFirst(2)))
            } else if trimmed.hasPrefix("path: "), package != nil {
                location = String(trimmed.dropFirst(6))
            }
        }
        appendCurrent()
        return result
    }

    static func parseCargo(_ text: String, managerPath: String, installLocation: String) -> [CLITool] {
        var result: [CLITool] = []
        var package: String?
        var version = ""
        var binaries: [String] = []

        func appendCurrent() {
            guard let package, !binaries.isEmpty else { return }
            result.append(CLITool(
                manager: .cargo,
                package: package,
                version: version,
                executables: binaries,
                installLocation: installLocation,
                managerPath: managerPath
            ))
        }

        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            if let match = line.range(of: #"^([^\s]+) v([^\s:]+):$"#, options: .regularExpression) {
                appendCurrent()
                let header = String(line[match])
                let parts = header.split(separator: " ")
                package = parts.first.map(String.init)
                version = parts.count > 1 ? String(parts[1].dropFirst().dropLast()) : ""
                binaries = []
            } else if line.first?.isWhitespace == true, package != nil {
                let binary = line.trimmingCharacters(in: .whitespaces)
                if !binary.isEmpty { binaries.append(binary) }
            }
        }
        appendCurrent()
        return result
    }

    private static func discover(_ manager: CLIManager) -> (tools: [CLITool], warnings: [String]) {
        guard manager != .unmanaged else { return ([], []) }
        let paths = executablePaths(for: manager)
        guard !paths.isEmpty else { return ([], []) }
        var tools: [CLITool] = []
        var warnings: [String] = []
        for path in paths {
            do {
                var result: Result?
                switch manager {
                case .homebrew, .homebrewCask:
                    let isCask = manager == .homebrewCask
                    result = try run(path, ["list", isCask ? "--cask" : "--formula", "--versions"])
                    if let result, result.status == 0 {
                        let prefixResult = try run(path, ["--prefix"])
                        if prefixResult.status == 0 {
                            let prefix = prefixResult.output.trimmingCharacters(in: .whitespacesAndNewlines)
                            tools.append(contentsOf: parseHomebrew(
                                result.output, prefix: prefix, managerPath: path, manager: manager,
                                container: isCask ? "Caskroom" : "Cellar"
                            ))
                        } else {
                            warnings.append("Homebrew could not report its install prefix: \(prefixResult.error)")
                        }
                    }
                case .npm:
                    let rootResult = try run(path, ["root", "--global", "--offline"])
                    guard rootResult.status == 0 else {
                        result = rootResult
                        break
                    }
                    let root = URL(fileURLWithPath: rootResult.output.trimmingCharacters(in: .whitespacesAndNewlines), isDirectory: true)
                    result = try run(path, ["list", "--global", "--depth=0", "--json", "--offline"])
                    if let result, result.status == 0 {
                        let managerTools = parseNPM(result.output, root: root).map {
                            CLITool(manager: $0.manager, package: $0.package, version: $0.version,
                                    executables: $0.executables, installLocation: $0.installLocation, managerPath: path)
                        }
                        tools.append(contentsOf: managerTools)
                    }
                case .pipx:
                    result = try run(path, ["list", "--json"])
                    if let result, result.status == 0, let data = result.output.data(using: .utf8) {
                        tools.append(contentsOf: parsePipx(data, managerPath: path))
                    }
                case .uv:
                    result = try run(path, ["tool", "list", "--show-paths"])
                    if let result, result.status == 0 {
                        tools.append(contentsOf: parseUV(result.output, managerPath: path))
                    }
                case .cargo:
                    result = try run(path, ["install", "--list"])
                    let cargoHome = ProcessInfo.processInfo.environment["CARGO_HOME"]
                        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cargo").path
                    if let result, result.status == 0 {
                        tools.append(contentsOf: parseCargo(result.output, managerPath: path, installLocation: cargoHome + "/bin"))
                    }
                case .unmanaged:
                    result = nil
                }
                if let result, result.status != 0 {
                    let detail = result.error.isEmpty ? result.output : result.error
                    warnings.append("\(manager.title) inventory failed: \(detail.trimmingCharacters(in: .whitespacesAndNewlines))")
                }
            } catch {
                warnings.append("\(manager.title) inventory unavailable at \(path): \(error.localizedDescription)")
            }
        }
        return (Array(Dictionary(grouping: tools, by: \.id).compactMap(\.value.first)), warnings)
    }

    private static func parseHomebrew(_ text: String, prefix: String, managerPath: String,
                                      manager: CLIManager, container: String) -> [CLITool] {
        guard !prefix.isEmpty else { return [] }
        let formulaVersions = Dictionary(text.split(whereSeparator: \.isNewline).compactMap { line -> (String, String)? in
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let name = parts.first else { return nil }
            return (String(name), parts.dropFirst().first.map(String.init) ?? "")
        }, uniquingKeysWith: { first, _ in first })
        let fm = FileManager.default
        var binaries: [String: [String]] = [:]
        for folder in ["bin", "sbin"] {
            let directory = URL(fileURLWithPath: prefix, isDirectory: true).appendingPathComponent(folder, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { continue }
            for child in children {
                let target = child.resolvingSymlinksInPath().path
                guard let range = target.range(of: "/\(container)/") else { continue }
                let tail = target[range.upperBound...]
                guard let formula = tail.split(separator: "/").first.map(String.init),
                      formulaVersions[formula] != nil else { continue }
                binaries[formula, default: []].append(child.lastPathComponent)
            }
        }
        return binaries.keys.sorted().compactMap { package in
            guard let version = formulaVersions[package] else { return nil }
            let formulaPath = URL(fileURLWithPath: prefix, isDirectory: true)
                .appendingPathComponent(container, isDirectory: true)
                .appendingPathComponent(package, isDirectory: true).path
            return CLITool(manager: manager, package: package, version: version,
                           executables: binaries[package, default: []].sorted(),
                           installLocation: formulaPath, managerPath: managerPath)
        }
    }

    private static func executablePaths(for manager: CLIManager) -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let nvm = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        let versions = (try? FileManager.default.contentsOfDirectory(at: nvm, includingPropertiesForKeys: nil)) ?? []
        let nodeBins = versions.map { $0.appendingPathComponent("bin", isDirectory: true) }
        return managerExecutablePaths(for: manager, home: home, nodeVersionDirectories: nodeBins)
    }

    static func managerExecutablePaths(for manager: CLIManager, home: URL,
                                       nodeVersionDirectories: [URL]) -> [String] {
        let name: String
        switch manager {
        case .homebrew, .homebrewCask: name = "brew"
        case .npm: name = "npm"
        case .pipx: name = "pipx"
        case .uv: name = "uv"
        case .cargo: name = "cargo"
        case .unmanaged: return []
        }
        let directories = [
            "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin",
            home.appendingPathComponent(".cargo/bin").path, home.appendingPathComponent(".local/bin").path,
            home.appendingPathComponent(".volta/bin").path, home.appendingPathComponent(".asdf/shims").path
        ] + nodeVersionDirectories.map(\.path)
        var seen = Set<String>()
        return directories.compactMap { directory in
            let path = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(name).path
            guard seen.insert(path).inserted, FileManager.default.isExecutableFile(atPath: path) else { return nil }
            return path
        }
    }

    private static func run(_ executable: String, _ arguments: [String]) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = processEnvironment(for: executable)
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let group = DispatchGroup()
        var stdout = Data()
        var stderr = Data()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            stdout = output.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            stderr = errors.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2, execute: timeout)
        process.waitUntilExit()
        timeout.cancel()
        group.wait()
        return Result(
            output: String(decoding: stdout, as: UTF8.self),
            error: String(decoding: stderr, as: UTF8.self),
            status: process.terminationStatus
        )
    }

    private static func processEnvironment(for executable: String) -> [String: String] {
        processEnvironment(
            base: ProcessInfo.processInfo.environment,
            managerDirectory: URL(fileURLWithPath: executable).deletingLastPathComponent().path,
            home: FileManager.default.homeDirectoryForCurrentUser
        )
    }

    static func processEnvironment(base: [String: String], managerDirectory: String, home: URL) -> [String: String] {
        var environment = base
        environment["HOMEBREW_NO_ANALYTICS"] = "1"
        environment["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        environment["npm_config_offline"] = "true"
        environment["UV_OFFLINE"] = "true"
        environment["CARGO_NET_OFFLINE"] = "true"
        let standardPaths = [managerDirectory,
            "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin",
            home.appendingPathComponent(".cargo/bin").path,
            home.appendingPathComponent(".local/bin").path,
            home.appendingPathComponent(".volta/bin").path,
            home.appendingPathComponent(".asdf/shims").path,
            "/usr/bin", "/bin", "/usr/sbin", "/sbin"
        ]
        environment["PATH"] = standardPaths.uniqued().joined(separator: ":")
        return environment
    }
}

enum CLIUninstallError: LocalizedError {
    case failed(manager: String, status: Int32, detail: String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case let .failed(manager, status, detail):
            return "\(manager) exited with status \(status): \(detail)"
        case let .unsupported(package):
            return "Clean Crumbs cannot safely remove unmanaged command \(package)."
        }
    }
}

private extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
