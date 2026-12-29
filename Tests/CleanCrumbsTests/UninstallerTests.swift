import Foundation
import XCTest
@testable import CleanCrumbs

final class UninstallerTests: XCTestCase {
    private let app = AppItem(
        url: URL(fileURLWithPath: "/Applications/Roblox.app", isDirectory: true),
        name: "Roblox",
        bundleID: "com.roblox.RobloxPlayer"
    )

    func testMatchesTargetAppByBundleIdentifier() {
        XCTAssertTrue(AppProcessMatcher.matches(
            bundleIdentifier: "com.roblox.RobloxPlayer",
            executableURL: nil,
            app: app
        ))
    }

    func testMatchesHelperProcessInsideAppBundle() {
        XCTAssertTrue(AppProcessMatcher.matches(
            bundleIdentifier: "com.roblox.RobloxPlayer.MenuBar",
            executableURL: URL(fileURLWithPath:
                "/Applications/Roblox.app/Contents/MacOS/RobloxMenuBar.app/Contents/MacOS/RobloxMenuBar"),
            app: app
        ))
    }

    func testDoesNotMatchSiblingBundleOrUnrelatedProcess() {
        XCTAssertFalse(AppProcessMatcher.matches(
            bundleIdentifier: "com.example.other",
            executableURL: URL(fileURLWithPath: "/Applications/Roblox.app-copy/Contents/MacOS/Helper"),
            app: app
        ))
        XCTAssertFalse(AppProcessMatcher.matches(
            bundleIdentifier: nil,
            executableURL: URL(fileURLWithPath: "/Applications/Other.app/Contents/MacOS/Other"),
            app: app
        ))
    }
}
