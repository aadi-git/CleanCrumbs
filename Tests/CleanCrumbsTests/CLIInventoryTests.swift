import Foundation
import XCTest
@testable import CleanCrumbs

final class CLIInventoryTests: XCTestCase {
    func testNPMInventoryKeepsOnlyGlobalPackagesThatInstallExecutables() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let package = root.appendingPathComponent("@scope/tool", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try Data(#"{"bin":{"tool":"bin/tool","tool-admin":"bin/admin"}}"#.utf8)
            .write(to: package.appendingPathComponent("package.json"))
        let output = #"{"dependencies":{"@scope/tool":{"version":"2.4.0"},"library-only":{"version":"1.0.0"}}}"#

        let tools = CLIInventory.parseNPM(output, root: root)

        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools[0].package, "@scope/tool")
        XCTAssertEqual(tools[0].executables, ["tool", "tool-admin"])
    }

    func testCargoInventoryMapsPackagesToTheirBinaries() {
        let output = """
        ripgrep v14.1.1:
            rg
        fd-find v10.2.0:
            fd
        """

        let tools = CLIInventory.parseCargo(output, managerPath: "/usr/bin/cargo", installLocation: "/Users/test/.cargo/bin")

        XCTAssertEqual(tools.map(\.package), ["ripgrep", "fd-find"])
        XCTAssertEqual(tools.map(\.executables), [["rg"], ["fd"]])
        XCTAssertEqual(tools.map(\.version), ["14.1.1", "10.2.0"])
    }

    func testUVInventoryDoesNotCarryBinariesIntoTheNextPackage() {
        let output = """
        ruff v0.15.7
        - ruff
        - ruff-lsp
        path: /Users/test/.local/bin
        black v25.1.0
        - black
        path: /Users/test/.local/bin
        """

        let tools = CLIInventory.parseUV(output, managerPath: "/opt/homebrew/bin/uv")

        XCTAssertEqual(tools.map(\.package), ["ruff", "black"])
        XCTAssertEqual(tools.map(\.executables), [["ruff", "ruff-lsp"], ["black"]])
        XCTAssertEqual(tools.map(\.installLocation), ["/Users/test/.local/bin", "/Users/test/.local/bin"])
    }

    func testPipxInventoryExcludesPackagesWithoutCommandLineApps() throws {
        let data = Data("""
        {
          "venvs": {
            "httpie": {
              "metadata": {
                "main_package": {
                  "package": "httpie",
                  "package_version": "3.2.4",
                  "apps": ["http", "https"],
                  "apps_of_dependencies": []
                }
              }
            },
            "library-only": {
              "metadata": {
                "main_package": {
                  "package": "library-only",
                  "package_version": "1.0.0",
                  "apps": [],
                  "apps_of_dependencies": []
                }
              }
            }
          }
        }
        """.utf8)

        let tools = CLIInventory.parsePipx(data, managerPath: "/opt/homebrew/bin/pipx")

        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools[0].package, "httpie")
        XCTAssertEqual(tools[0].executables, ["http", "https"])
    }

    func testManagerRemovalCommandsAreScopedAndNeverUseSudo() {
        XCTAssertEqual(CLIManager.homebrew.uninstallArguments(for: "jq"), ["uninstall", "--formula", "jq"])
        XCTAssertEqual(CLIManager.homebrewCask.uninstallArguments(for: "example"),
                       ["uninstall", "--cask", "example"])
        XCTAssertEqual(CLIManager.npm.uninstallArguments(for: "@scope/tool"),
                       ["uninstall", "--global", "--ignore-scripts", "@scope/tool"])
        XCTAssertEqual(CLIManager.pipx.uninstallArguments(for: "httpie"), ["uninstall", "httpie"])
        XCTAssertEqual(CLIManager.uv.uninstallArguments(for: "ruff"), ["tool", "uninstall", "ruff"])
        XCTAssertEqual(CLIManager.cargo.uninstallArguments(for: "ripgrep"), ["uninstall", "ripgrep"])
        XCTAssertTrue(CLIManager.unmanaged.uninstallArguments(for: "manual-tool").isEmpty)
        XCTAssertFalse(CLIManager.allCases.flatMap { $0.uninstallArguments(for: "example") }.contains("sudo"))
    }

    func testManagerDiscoveryUsesKnownDirectoriesInsteadOfArbitraryPathEntries() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home", isDirectory: true)
        let trusted = home.appendingPathComponent(".local/bin/npm")
        let arbitrary = root.appendingPathComponent("attacker-bin/npm")
        for executable in [trusted, arbitrary] {
            try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        }

        let paths = CLIInventory.managerExecutablePaths(for: .npm, home: home, nodeVersionDirectories: [])

        XCTAssertTrue(paths.contains(trusted.path))
        XCTAssertFalse(paths.contains(arbitrary.path))
    }

    func testManagerSubprocessEnvironmentDropsInheritedPath() {
        let environment = CLIInventory.processEnvironment(
            base: ["PATH": "/tmp/attacker-bin:/usr/bin", "KEEP_ME": "value"],
            managerDirectory: "/tmp/manager/bin",
            home: URL(fileURLWithPath: "/tmp/cleancrumbs-test-home")
        )
        let paths = environment["PATH"]?.split(separator: ":").map(String.init) ?? []

        XCTAssertEqual(paths.first, "/tmp/manager/bin")
        XCTAssertFalse(paths.contains("/tmp/attacker-bin"))
        XCTAssertTrue(paths.contains("/usr/bin"))
        XCTAssertEqual(environment["KEEP_ME"], "value")
    }

    func testCLIDataMatchingUsesPackageOrExecutableName() {
        let tool = CLITool(manager: .cargo, package: "ripgrep", version: "14.1.1",
                           executables: ["rg"], installLocation: "/Users/test/.cargo/bin",
                           managerPath: "/Users/test/.cargo/bin/cargo")

        XCTAssertEqual(Finder.cliMatches("ripgrep", [tool]), [tool])
        XCTAssertEqual(Finder.cliMatches("com.example.ripgrep", [tool]), [tool])
        XCTAssertEqual(Finder.cliMatches("rg", [tool]), [tool])
        XCTAssertTrue(Finder.cliMatches("different", [tool]).isEmpty)
    }

    func testUnmanagedCommandsCannotBeRemovedByCleanCrumbs() {
        let tool = CLITool(manager: .unmanaged, package: "manual-tool", version: "Unknown",
                           executables: ["manual-tool"], installLocation: "/Users/test/bin/manual-tool",
                           managerPath: "/Users/test/bin/manual-tool")

        XCTAssertThrowsError(try CLIInventory.uninstall(tool))
    }
}
