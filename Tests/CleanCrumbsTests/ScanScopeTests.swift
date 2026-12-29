import Foundation
import XCTest
@testable import CleanCrumbs

final class ScanScopeTests: XCTestCase {
    func testBasicScopeIsSubsetOfAdvancedScope() {
        XCTAssertEqual(ScanMode.basic.locations, ScanLocation.basicNames)
        XCTAssertTrue(ScanMode.basic.locations.isSubset(of: ScanMode.advanced.locations))
        XCTAssertEqual(ScanMode.advanced.locations, Set(Finder.places))
    }

    func testScanTargetsIncludesOnlySelectedExistingLocations() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library", isDirectory: true)
        for place in ["Caches", "Preferences"] {
            try FileManager.default.createDirectory(at: library.appendingPathComponent(place),
                                                    withIntermediateDirectories: true)
        }

        let targets = Finder.scanTargets(in: library, selectedPlaces: ["Caches", "Preferences", "Unknown"])

        XCTAssertEqual(targets.map(\.place), ["Caches", "Preferences"])
    }

    @MainActor
    func testModelDefaultsToBasicWithoutStartingAScan() {
        let suite = "ScanScopeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = Model(defaults: defaults)

        XCTAssertEqual(model.scanMode, .basic)
        XCTAssertEqual(model.selectedScanPlaces, ScanMode.basic.locations)
        XCTAssertFalse(model.hasScanned)
    }

    @MainActor
    func testModelRestoresSavedCustomLocations() {
        let suite = "ScanScopeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ScanMode.advanced.rawValue, forKey: "scanScopeMode")
        defaults.set(["Caches", "Logs", "Unknown"], forKey: "scanScopePlaces")

        let model = Model(defaults: defaults)

        XCTAssertEqual(model.scanMode, .advanced)
        XCTAssertEqual(model.selectedScanPlaces, Set(["Caches", "Logs"]))
    }

    @MainActor
    func testCompletedDashboardScanNavigatesToClean() {
        let suite = "ScanScopeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Model(defaults: defaults)
        model.page = .dashboard

        model.navigateAfterScanCompletion(startingPage: .dashboard)

        XCTAssertEqual(model.page, .leftovers)
    }

    @MainActor
    func testScanCompletionPreservesNavigationWhenNotStartedOnDashboardOrUserMovedAway() {
        let suite = "ScanScopeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Model(defaults: defaults)
        model.page = .dashboard

        model.navigateAfterScanCompletion(startingPage: .leftovers)
        XCTAssertEqual(model.page, .dashboard)

        model.page = .settings
        model.navigateAfterScanCompletion(startingPage: .dashboard)
        XCTAssertEqual(model.page, .settings)
    }
}
