import Defaults
import Foundation
import Testing
import XCTest
@testable import WhichSpace

/// UserDefaults is thread-safe but not marked Sendable in the SDK.
extension UserDefaults: @unchecked @retroactive Sendable {}

// MARK: - TestSuite

/// A test UserDefaults suite with its associated name.
struct TestSuite {
    let suite: UserDefaults
    let suiteName: String
}

// MARK: - TestSuiteFactory

/// Creates isolated UserDefaults suites for testing.
///
/// Uses real UserDefaults with unique suite names for test isolation.
/// Orphaned plist files from previous test runs are cleaned up automatically
/// at the start of each test run (cfprefsd prevents reliable cleanup of
/// current run's files).
enum TestSuiteFactory {
    private static let testSuitePrefix = "WhichSpaceTests"
    private static let plistSuffix = ".plist"
    private static let cleanupOnce: Void = {
        cleanupOrphanedTestFiles()
    }()

    /// Creates a new UserDefaults suite with a unique name.
    ///
    /// Each call returns a fresh, empty suite suitable for test isolation.
    /// The suite name includes a UUID to prevent collisions.
    static func createSuite() -> TestSuite {
        _ = cleanupOnce
        let name = "\(testSuitePrefix).\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        // A suite is inserted into the search list after the host application's
        // own domain, so the developer's real preferences outrank it. That stays
        // invisible until a key is written back to its default value, which the
        // Defaults library records by removing the key rather than storing it -
        // the read then falls through to whatever the host has set. Dropping the
        // host domain from this instance keeps a suite genuinely isolated.
        if let bundleID = Bundle.main.bundleIdentifier {
            suite.removeSuite(named: bundleID)
        }
        return TestSuite(suite: suite, suiteName: name)
    }

    /// Removes a test suite's persistent domain.
    ///
    /// Note: The plist file may remain on disk due to cfprefsd caching.
    /// These orphaned files are cleaned up at the start of the next test run.
    static func destroySuite(_ testSuite: TestSuite) {
        testSuite.suite.removePersistentDomain(forName: testSuite.suiteName)
    }

    /// Cleans up orphaned test plist files from previous test runs.
    ///
    /// Called once per test run. Files from previous runs are safe to delete
    /// because cfprefsd has long since forgotten about them.
    private static func cleanupOrphanedTestFiles() {
        let prefsURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Preferences")

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: prefsURL,
            includingPropertiesForKeys: nil
        ) else { return }

        for file in files where isTestSuitePlist(filename: file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Matches test suite plist filenames: "WhichSpaceTests.UUID.plist"
    private static func isTestSuitePlist(filename: String) -> Bool {
        let prefix = "\(testSuitePrefix)."
        guard filename.hasPrefix(prefix), filename.hasSuffix(plistSuffix) else {
            return false
        }

        let uuidStart = filename.index(filename.startIndex, offsetBy: prefix.count)
        let uuidEnd = filename.index(filename.endIndex, offsetBy: -plistSuffix.count)
        guard uuidStart < uuidEnd else {
            return false
        }

        let uuidString = String(filename[uuidStart ..< uuidEnd])
        return UUID(uuidString: uuidString) != nil
    }
}

// MARK: - IsolatedDefaultsTestCase

// Base class for test cases that need isolated Defaults.
//
// Each test gets its own `DefaultsStore` backed by a unique UserDefaults suite,
// providing complete isolation between tests.
//
// ## Parallel Test Safety
// Because each test uses its own suite, tests can safely run in parallel.
//
// ## Usage
// ```swift
// final class MyTests: IsolatedDefaultsTestCase {
//     func testSomething() {
//         // Use self.store for isolated Defaults access
//         store.showAllSpaces = true
//         XCTAssertTrue(store.showAllSpaces)
//     }
// }
// ```
// swiftformat:disable preferFinalClasses
@MainActor
// swiftlint:disable:next final_class final_test_case
class IsolatedDefaultsTestCase: XCTestCase {
    // swiftformat:enable preferFinalClasses

    // swiftlint:disable test_case_accessibility
    // The isolated store for this test, backed by a per-test suite.
    private(set) var store: DefaultsStore!

    /// The underlying UserDefaults suite (for direct access if needed).
    var suite: UserDefaults {
        store.suite
    }

    /// The test suite with its name.
    private var testSuite: TestSuite!
    // swiftlint:enable test_case_accessibility

    override func setUp() async throws {
        try await super.setUp()

        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
    }

    override func tearDown() async throws {
        if let store, let testSuite {
            store.resetAll()
            TestSuiteFactory.destroySuite(testSuite)
        }
        store = nil
        testSuite = nil
        try await super.tearDown()
    }
}

// MARK: - Defaults Isolation Guard Tests

/// Tests that verify the test isolation infrastructure itself works correctly.
@MainActor
struct DefaultsIsolationGuardTests {
    private let store: DefaultsStore
    private let testSuite: TestSuite

    init() {
        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
    }

    /// Verifies that per-test suite isolation works.
    @Test("store uses an isolated suite, not the standard one")
    func storeHasIsolatedSuite() {
        #expect(store.suite != UserDefaults.standard)
    }

    /// Verifies store operations work correctly.
    @Test("store operations round-trip")
    func storeOperations() {
        #expect(!store.showAllSpaces)
        #expect(store.sizeScale == Layout.defaultSizeScale)
        #expect(store.inactiveSpaceOpacity == Layout.defaultInactiveSpaceOpacity)
        #expect(!store.scrollHapticFeedback)
        #expect(store.scrollHapticIntensity == Layout.defaultScrollHapticIntensity)
        #expect(!store.shrinkIconToFit)
        #expect(store.spaceColors.isEmpty)

        store.showAllSpaces = true
        store.sizeScale = 80.0
        store.inactiveSpaceOpacity = 0
        store.spaceColors = [1: SpaceColors(foreground: .red, background: .blue)]

        #expect(store.showAllSpaces)
        #expect(store.sizeScale == 80.0)
        #expect(store.inactiveSpaceOpacity == Layout.inactiveSpaceOpacityRange.lowerBound)
        #expect(store.spaceColors.count == 1)

        store.resetAll()
        #expect(!store.showAllSpaces)
        #expect(store.sizeScale == Layout.defaultSizeScale)
    }

    @Test("numbering picker maps onto both stored keys")
    func spaceNumberingMapsOntoStoredKeys() {
        #expect(store.spaceNumbering == .acrossDisplays)

        store.spaceNumbering = .acrossDisplaysScreenOrder
        #expect(!store.localSpaceNumbers)
        #expect(store.screenOrderNumbering)

        store.spaceNumbering = .perDisplay
        #expect(store.localSpaceNumbers)
        #expect(!store.screenOrderNumbering)

        // Restarted numbering wins over a stray screen order flag
        store.screenOrderNumbering = true
        #expect(store.spaceNumbering == .perDisplay)

        store.spaceNumbering = .acrossDisplays
        #expect(!store.localSpaceNumbers)
        #expect(!store.screenOrderNumbering)
    }

    @Test("legacy dimming preference migrates to opacity")
    func legacyDimmingPreferenceMigratesToOpacity() {
        let legacySuite = TestSuiteFactory.createSuite()
        legacySuite.suite.set(false, forKey: "dimInactiveSpaces")

        let migratedStore = DefaultsStore(suite: legacySuite.suite, domainName: legacySuite.suiteName)

        #expect(migratedStore.inactiveSpaceOpacity == 100)
        #expect(legacySuite.suite.object(forKey: "dimInactiveSpaces") == nil)
        migratedStore.resetAll()
        TestSuiteFactory.destroySuite(legacySuite)
    }

    @Test("explicit opacity survives legacy dimming migration")
    func explicitOpacitySurvivesMigration() {
        let legacySuite = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(legacySuite) }
        legacySuite.suite.set(false, forKey: "dimInactiveSpaces")
        legacySuite.suite.set(65.0, forKey: "inactiveSpaceOpacity")

        let store = DefaultsStore(suite: legacySuite.suite, domainName: legacySuite.suiteName)

        #expect(store.inactiveSpaceOpacity == 65)
        #expect(legacySuite.suite.object(forKey: "dimInactiveSpaces") == nil)
    }

    @Test("legacy single-Space preference migrates once", arguments: [true, false])
    func migrateSingleSpacePreference(enabled: Bool) {
        let legacy = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(legacy) }
        legacy.suite.set(enabled, forKey: "hideSingleSpace")
        _ = KeySpecs.minimumSpacesPerDisplay.key(suite: legacy.suite)
        let migrated = DefaultsStore(suite: legacy.suite, domainName: legacy.suiteName)

        #expect(migrated.minimumSpacesPerDisplay == (enabled ? 2 : 1))
        #expect(!migrated.countFullscreenApps)
        #expect(migrated.keepOneIconVisible == !enabled)
        #expect(legacy.suite.persistentDomain(forName: legacy.suiteName)?["hideSingleSpace"] == nil)

        migrated.minimumSpacesPerDisplay = 4
        migrated.keepOneIconVisible = enabled
        legacy.suite.set(enabled, forKey: "hideSingleSpace")
        let reopened = DefaultsStore(suite: legacy.suite, domainName: legacy.suiteName)
        #expect(reopened.minimumSpacesPerDisplay == 4)
        #expect(reopened.keepOneIconVisible == enabled)
        #expect(legacy.suite.persistentDomain(forName: legacy.suiteName)?["hideSingleSpace"] == nil)
    }

    @Test(
        "a Space picker limit of zero migrates to a style without app icons",
        arguments: [(nil, .name), (.both, .name), (SpacePickerStyle.none, .none)]
        as [(SpacePickerStyle?, SpacePickerStyle)]
    )
    func migrateSpacePickerWithoutAppIcons(saved: SpacePickerStyle?, expected: SpacePickerStyle) {
        let legacy = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(legacy) }
        legacy.suite.set(0, forKey: "spacePickerMaxAppIcons")
        if let saved {
            legacy.suite.set(saved.rawValue, forKey: "spacePickerStyle")
        }

        let migrated = DefaultsStore(suite: legacy.suite, domainName: legacy.suiteName)
        #expect(migrated.spacePickerStyle == expected)
        #expect(migrated.spacePickerMaxAppIcons == Layout.defaultSpacePickerMaxAppIcons)

        // A style chosen later survives the next launch
        migrated.spacePickerStyle = .icons
        let reopened = DefaultsStore(suite: legacy.suite, domainName: legacy.suiteName)
        #expect(reopened.spacePickerStyle == .icons)
    }

    /// Verifies that KeySpecs matches Defaults.Keys definitions.
    @Test("KeySpecs.allKeyNames matches Defaults.Keys")
    func keySpecsMatchDefaultsKeys() {
        let expectedKeyNames: Set = [
            "availableUpdateVersion",
            "classicSpaceSwitching",
            "clickToSwitchSpaces",
            "confirmCloseSpace",
            "countFullscreenApps",
            "displayOrder",
            "displaySpaceBadges",
            "displaySpaceColors",
            "displaySpaceFonts",
            "displaySpaceIconStyles",
            "displaySpaceLabels",
            "displaySpaceLabelStyles",
            "displaySpaceSkinTones",
            "displaySpaceSounds",
            "displaySpaceSymbolGaps",
            "displaySpaceSymbolPositions",
            "displaySpaceSymbols",
            "displaySpaceSymbolWraps",
            "emojiPickerSkinTone",
            "fullscreenIconStyle",
            "hiddenSpaces",
            "hideEmptySpaces",
            "hideFullscreenApps",
            "horizontalScrollEnabled",
            "hotkeysMoveSkipEmptySpaces",
            "hotkeysSendSkipEmptySpaces",
            "hotkeysSkipEmptySpaces",
            "inactiveSpaceOpacity",
            "includeNightlyUpdates",
            "instantSwipes",
            "invertHorizontalScroll",
            "invertVerticalScroll",
            "keepOneIconVisible",
            "leftClickAction",
            "localSpaceNumbers",
            "middleClickAction",
            "minimumSpacesPerDisplay",
            "moveToApplicationsFolderAlertSuppress",
            "paddingScale",
            "preserveSystemSpaceNumbers",
            "rightClickAction",
            "screenOrderNumbering",
            "scrollHapticFeedback",
            "scrollHapticIntensity",
            "scrollSensitivity",
            "scrollWrapAround",
            "separatorColor",
            "separatorStyle",
            "showAllDisplays",
            "showAllSpaces",
            "showLabelsInMissionControl",
            "shrinkIconToFit",
            "sizeScale",
            "soundName",
            "spaceBadges",
            "spaceColors",
            "spaceFonts",
            "spaceIconStyles",
            "spaceLabels",
            "spaceLabelStyles",
            "spaceOrders",
            "spacePickerEmptyIndicator",
            "spacePickerMaxAppIcons",
            "spacePickerStyle",
            "spaceSkinTones",
            "spaceSounds",
            "spaceStyleMigrationVersion",
            "spaceSymbolGaps",
            "spaceSymbolPositions",
            "spaceSymbols",
            "spaceSymbolWraps",
            "verticalScrollEnabled",
        ]

        #expect(KeySpecs.allKeyNames == expectedKeyNames)
    }

    /// The shrink ladder resets on a width-affecting edit and holds still for
    /// a repaint, so the two groups must together cover every icon key exactly
    /// once. A key missing from both is never observed at all.
    @Test("width-affecting and width-neutral keys partition the icon keys")
    func widthKeyGroupsPartitionIconKeys() {
        let iconNames = KeySpecs.allKeyNames.subtracting(KeySpecs.nonIconKeyNames)

        #expect(KeySpecs.widthNeutralKeyNames.isSubset(of: iconNames))
        #expect(store.widthAffectingKeys.count + store.widthNeutralIconKeys.count == iconNames.count)
        #expect(store.widthNeutralIconKeys.count == KeySpecs.widthNeutralKeyNames.count)
    }

    /// A new key is width-affecting until named otherwise: an unnecessary
    /// reflow costs a repaint, a missed one strands the icon at a size it no
    /// longer needs.
    @Test("geometry keys are width-affecting and colors are not")
    func widthKeyGroupsClassifyByGeometry() {
        for spec in [KeySpecs.paddingScale.name, KeySpecs.sizeScale.name, KeySpecs.shrinkIconToFit.name] {
            #expect(!KeySpecs.widthNeutralKeyNames.contains(spec))
        }
        for spec in [KeySpecs.spaceColors.name, KeySpecs.separatorColor.name] {
            #expect(KeySpecs.widthNeutralKeyNames.contains(spec))
        }
    }

    /// Verifies that two tests get different suites.
    @Test("suite isolation A: setting a value should not affect other tests")
    func suiteIsolationFirstTest() {
        store.showAllSpaces = true
    }

    @Test("suite isolation B: starts with default value")
    func suiteIsolationSecondTest() {
        #expect(!store.showAllSpaces)
    }
}
