import AppKit
import XCTest
@testable import CleanCrumbs

final class AppLifecycleTests: XCTestCase {
    @MainActor
    func testAppTerminatesWhenLastWindowCloses() {
        XCTAssertTrue(AppDelegate().applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }
}
