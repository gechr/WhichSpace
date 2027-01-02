import AppKit
import Testing
import XCTest
@testable import WhichSpace

// MARK: - CodableColor Tests

struct CodableColorTests {
    @Test("round-trip conversion preserves red")
    func roundTripConversion() {
        let original = NSColor.red
        let codable = CodableColor(from: original)
        let restored = codable.toNSColor()

        #expect(abs(restored.redComponent - 1.0) < 0.001)
        #expect(abs(restored.greenComponent - 0.0) < 0.001)
        #expect(abs(restored.blueComponent - 0.0) < 0.001)
        #expect(abs(restored.alphaComponent - 1.0) < 0.001)
    }

    @Test("preserves alpha component")
    func preservesAlpha() {
        let original = NSColor.blue.withAlphaComponent(0.5)
        let codable = CodableColor(from: original)
        let restored = codable.toNSColor()

        #expect(abs(restored.alphaComponent - 0.5) < 0.001)
    }

    @Test("custom color round-trip")
    func customColor() {
        let original = NSColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 0.9)
        let codable = CodableColor(from: original)
        let restored = codable.toNSColor()

        #expect(abs(restored.redComponent - 0.25) < 0.001)
        #expect(abs(restored.greenComponent - 0.5) < 0.001)
        #expect(abs(restored.blueComponent - 0.75) < 0.001)
        #expect(abs(restored.alphaComponent - 0.9) < 0.001)
    }

    @Test("JSON encode/decode round-trip")
    func jsonEncodeDecode() throws {
        let original = CodableColor(from: NSColor.green)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CodableColor.self, from: data)

        #expect(abs(decoded.red - original.red) < 0.001)
        #expect(abs(decoded.green - original.green) < 0.001)
        #expect(abs(decoded.blue - original.blue) < 0.001)
        #expect(abs(decoded.alpha - original.alpha) < 0.001)
    }
}

// MARK: - CodableSpaceColors Tests

struct CodableSpaceColorsTests {
    @Test("round-trip conversion preserves white/black")
    func roundTripConversion() throws {
        let original = SpaceColors(
            foreground: .white,
            background: .black,
            symbol: .green,
            symbolBackground: .red
        )
        let codable = CodableSpaceColors(from: original)
        let restored = try #require(codable.toSpaceColors())

        #expect(abs(restored.foreground.redComponent - 1.0) < 0.001)
        #expect(abs(restored.foreground.greenComponent - 1.0) < 0.001)
        #expect(abs(restored.foreground.blueComponent - 1.0) < 0.001)
        #expect(abs(restored.background.redComponent - 0.0) < 0.001)
        #expect(abs(restored.background.greenComponent - 0.0) < 0.001)
        #expect(abs(restored.background.blueComponent - 0.0) < 0.001)
        #expect(restored.symbol == .green)
        #expect(restored.symbolBackground == .red)
    }

    @Test("JSON encode/decode round-trip")
    func jsonEncodeDecode() throws {
        let original = CodableSpaceColors(from: SpaceColors(foreground: .red, background: .blue))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CodableSpaceColors.self, from: data)

        #expect(abs(decoded.foreground.red - original.foreground.red) < 0.001)
        #expect(abs(decoded.background.blue - original.background.blue) < 0.001)
    }

    @Test("legacy JSON without optional symbol colors decodes")
    func legacyJSONDecodes() throws {
        let data = Data("""
        {
          "foreground": {"red": 1, "green": 0, "blue": 0, "alpha": 1},
          "background": {"red": 0, "green": 0, "blue": 1, "alpha": 1}
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(CodableSpaceColors.self, from: data)
        let restored = try #require(decoded.toSpaceColors())

        #expect(restored.symbol == nil)
        #expect(restored.symbolBackground == nil)
    }
}

// MARK: - CodableSpaceFont Tests

struct CodableSpaceFontTests {
    @Test("round-trip conversion preserves point size")
    func roundTripConversion() throws {
        let originalFont = NSFont.systemFont(ofSize: 14)
        let original = SpaceFont(font: originalFont)
        let codable = CodableSpaceFont(from: original)
        let restored = try #require(codable.toSpaceFont())

        #expect(restored.font.pointSize == 14)
    }

    @Test("preserves font name")
    func preservesFontName() {
        let originalFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let original = SpaceFont(font: originalFont)
        let codable = CodableSpaceFont(from: original)

        #expect(codable.name == originalFont.fontName)
        #expect(codable.size == 12)
    }

    @Test("private system font names restore at the recorded size")
    func privateSystemFontRestores() throws {
        // Written by older exports; NSFont(name:size:) resolves the private
        // name to the wrong size or not at all depending on system state
        let json = #"{"name":".AppleSystemUIFont","size":14}"#
        let codable = try JSONDecoder().decode(CodableSpaceFont.self, from: Data(json.utf8))
        let restored = try #require(codable.toSpaceFont())

        #expect(restored.font.pointSize == 14)
    }

    @Test("JSON encode/decode round-trip")
    func jsonEncodeDecode() throws {
        let original = CodableSpaceFont(from: SpaceFont(font: NSFont.systemFont(ofSize: 16)))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CodableSpaceFont.self, from: data)

        #expect(decoded.name == original.name)
        #expect(decoded.size == original.size)
    }

    @Test("invalid font name returns nil")
    func invalidFontReturnsNil() throws {
        let jsonString = """
        {"name": "NonExistentFontName12345", "size": 12.0}
        """
        let data = try #require(jsonString.data(using: .utf8))
        let decoded = try? JSONDecoder().decode(CodableSpaceFont.self, from: data)

        #expect(decoded != nil)
        #expect(decoded?.toSpaceFont() == nil)
    }
}

// MARK: - CodableBadge Tests

struct CodableBadgeTests {
    @Test("round-trip conversion preserves values")
    func roundTripConversion() throws {
        let original = SpaceBadge(character: "A", position: .topRight)
        let codable = CodableBadge(from: original)
        let restored = try #require(codable.toSpaceBadge())

        #expect(restored.character == "A")
        #expect(restored.position == .topRight)
    }

    @Test("emoji badge round-trip")
    func emojiBadgeRoundTrip() throws {
        let original = SpaceBadge(character: "🔴", position: .bottomLeft)
        let codable = CodableBadge(from: original)
        let restored = try #require(codable.toSpaceBadge())

        #expect(restored.character == "🔴")
        #expect(restored.position == .bottomLeft)
    }

    @Test("invalid position returns nil")
    func invalidPositionReturnsNil() throws {
        let jsonString = """
        {"character": "X", "position": "invalidPosition"}
        """
        let data = try #require(jsonString.data(using: .utf8))
        let decoded = try JSONDecoder().decode(CodableBadge.self, from: data)

        #expect(decoded.toSpaceBadge() == nil)
    }

    @Test("JSON encode/decode round-trip")
    func jsonEncodeDecode() throws {
        let original = CodableBadge(from: SpaceBadge(character: "B", position: .topLeft))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CodableBadge.self, from: data)

        #expect(decoded.character == "B")
        #expect(decoded.position == "topLeft")
    }
}

// MARK: - BackupSpacePreferences Tests

// swiftlint:disable:next type_body_length
struct BackupSpacePreferencesTests {
    @Test("empty initialization has empty collections")
    func emptyInitialization() {
        let prefs = BackupSpacePreferences()

        #expect(prefs.badges.isEmpty)
        #expect(prefs.colors.isEmpty)
        #expect(prefs.fonts.isEmpty)
        #expect(prefs.iconStyles.isEmpty)
        #expect(prefs.skinTones.isEmpty)
        #expect(prefs.symbols.isEmpty)
    }

    @Test("badges conversion round-trip")
    func badgesConversion() {
        let badges: [Int: SpaceBadge] = [
            1: SpaceBadge(character: "A", position: .topRight),
            2: SpaceBadge(character: "🔴", position: .bottomLeft),
        ]
        let prefs = BackupSpacePreferences(badges: badges)

        #expect(prefs.badges.count == 2)
        #expect(prefs.badges["1"] != nil)
        #expect(prefs.badges["2"] != nil)

        let restored = prefs.toBadges()
        #expect(restored.count == 2)
        #expect(restored[1]?.character == "A")
        #expect(restored[1]?.position == .topRight)
        #expect(restored[2]?.character == "🔴")
        #expect(restored[2]?.position == .bottomLeft)
    }

    @Test("colors conversion round-trip")
    func colorsConversion() throws {
        let colors: [Int: SpaceColors] = [
            1: SpaceColors(
                foreground: .red,
                background: .blue,
                symbol: .white,
                symbolBackground: .black
            ),
            2: SpaceColors(foreground: .green, background: .yellow),
        ]
        let prefs = BackupSpacePreferences(colors: colors)

        #expect(prefs.colors.count == 2)
        #expect(prefs.colors["1"] != nil)
        #expect(prefs.colors["2"] != nil)

        let restored = prefs.toSpaceColors()
        #expect(restored.count == 2)
        #expect(restored[1] != nil)
        #expect(restored[2] != nil)
        let symbol = try #require(restored[1]?.symbol?.usingColorSpace(.deviceRGB))
        let symbolBackground = try #require(restored[1]?.symbolBackground?.usingColorSpace(.deviceRGB))
        #expect(abs(symbol.redComponent - 1) < 0.001)
        #expect(abs(symbol.greenComponent - 1) < 0.001)
        #expect(abs(symbol.blueComponent - 1) < 0.001)
        #expect(abs(symbolBackground.redComponent) < 0.001)
        #expect(abs(symbolBackground.greenComponent) < 0.001)
        #expect(abs(symbolBackground.blueComponent) < 0.001)
    }

    // swiftlint:disable:next function_body_length
    @Test("icon styles conversion round-trip")
    func iconStylesConversion() {
        let styles: [Int: IconStyle] = [
            1: .circle,
            2: .hexagon,
            3: .square,
        ]
        let prefs = BackupSpacePreferences(iconStyles: styles)

        #expect(prefs.iconStyles["1"] == "circle")
        #expect(prefs.iconStyles["2"] == "hexagon")
        #expect(prefs.iconStyles["3"] == "square")

        let restored = prefs.toIconStyles()
        #expect(restored[1] == .circle)
        #expect(restored[2] == .hexagon)
        #expect(restored[3] == .square)
    }

    @Test("skin tones conversion round-trip")
    func skinTonesConversion() {
        let tones: [Int: SkinTone] = [
            1: .light,
            2: .mediumLight,
            3: .medium,
        ]
        let prefs = BackupSpacePreferences(skinTones: tones)

        let restored = prefs.toSkinTones()
        #expect(restored[1] == .light)
        #expect(restored[2] == .mediumLight)
        #expect(restored[3] == .medium)
    }

    @Test("symbols conversion round-trip")
    func symbolsConversion() {
        let symbols: [Int: String] = [
            1: "star.fill",
            2: "heart.fill",
            3: "moon.fill",
        ]
        let prefs = BackupSpacePreferences(symbols: symbols)

        #expect(prefs.symbols["1"] == "star.fill")
        #expect(prefs.symbols["2"] == "heart.fill")
        #expect(prefs.symbols["3"] == "moon.fill")

        let restored = prefs.toSymbols()
        #expect(restored[1] == "star.fill")
        #expect(restored[2] == "heart.fill")
        #expect(restored[3] == "moon.fill")
    }

    @Test("invalid non-numeric key is ignored")
    func invalidKeyIsIgnored() throws {
        let jsonString = """
        {
            "colors": {},
            "fonts": {},
            "iconStyles": {"invalid": "circle", "1": "square"},
            "skinTones": {},
            "symbols": {}
        }
        """
        let data = try #require(jsonString.data(using: .utf8))
        let decoded = try? JSONDecoder().decode(BackupSpacePreferences.self, from: data)

        #expect(decoded != nil)
        let restored = decoded?.toIconStyles()
        #expect(restored?.count == 1)
        #expect(restored?[1] == .square)
    }
}

// MARK: - BackupManager Tests

@MainActor
private final class StubUpdaterSettings: UpdaterSettingsProvider {
    var automaticallyChecksForUpdates: Bool
    var automaticallyDownloadsUpdates: Bool

    init(checks: Bool, downloads: Bool) {
        automaticallyChecksForUpdates = checks
        automaticallyDownloadsUpdates = downloads
    }
}

final class BackupManagerTests: IsolatedDefaultsTestCase {
    // swiftlint:disable line_length
    // MARK: - Encode/Decode Tests

    func testDecodeValidJSON() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": true,
                "dimInactiveSpaces": false,
                "hideEmptySpaces": true,
                "hideFullscreenApps": false,
                "hideSingleSpace": true,
                "launchAtLogin": false,
                "localSpaceNumbers": false,
                "showAllDisplays": true,
                "showAllSpaces": false,
                "sizeScale": 80.0,
                "soundName": "Pop",
                "uniqueIconsPerDisplay": true
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)

        XCTAssertEqual(backup.bundleId, "com.test.app")
        XCTAssertEqual(backup.version, "1.0.0")
        XCTAssertTrue(try XCTUnwrap(backup.settings.clickToSwitchSpaces))
        XCTAssertEqual(backup.settings.inactiveSpaceOpacity, 100)
        XCTAssertEqual(backup.settings.sizeScale, 80.0)
        XCTAssertEqual(backup.settings.soundName, "Pop")
    }

    func testDecodeOldBackupMissingNewerSettingsKeys() throws {
        // Backups exported by older app versions lack newer settings keys;
        // decoding must still succeed with defaults for the missing values.
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "0.1.0",
            "settings": {
                "clickToSwitchSpaces": true,
                "sizeScale": 80.0
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)

        XCTAssertTrue(try XCTUnwrap(backup.settings.clickToSwitchSpaces))
        XCTAssertEqual(backup.settings.sizeScale, 80.0)
        XCTAssertEqual(backup.settings.inactiveSpaceOpacity, Layout.defaultInactiveSpaceOpacity)
        XCTAssertEqual(backup.settings.minimumSpacesPerDisplay, 1)
        XCTAssertTrue(backup.settings.keepOneIconVisible)
        XCTAssertFalse(backup.settings.countFullscreenApps)
        XCTAssertFalse(backup.settings.hideEmptySpaces)
        XCTAssertFalse(backup.settings.horizontalScrollEnabled)
        XCTAssertFalse(backup.settings.invertHorizontalScroll)
        XCTAssertFalse(backup.settings.invertVerticalScroll)
        XCTAssertEqual(backup.settings.scrollSensitivity, Layout.defaultScrollSensitivity)
        XCTAssertFalse(backup.settings.shrinkIconToFit)
        XCTAssertNil(backup.settings.uniqueIconsPerDisplay)
        XCTAssertFalse(backup.settings.verticalScrollEnabled)
        XCTAssertEqual(backup.settings.soundName, "")
        XCTAssertTrue(backup.hotkeys.isEmpty)
    }

    func testHotkeysRoundTripAndAreOmittedWhenEmpty() throws {
        // Opaque strings here: the backup stores whatever the hotkey layer
        // hands it, so these tests need no real shortcut encoding
        let bindings = ["switchLeft": "encoded-left", "switchToSpace3": "encoded-3"]

        let json = try BackupManager.encode(store: store, hotkeys: bindings)
        let backup = try BackupManager.decode(jsonString: json)
        XCTAssertEqual(backup.hotkeys, bindings)

        let emptyJson = try BackupManager.encode(store: store)
        XCTAssertFalse(emptyJson.contains("\"hotkeys\""))
        let emptyBackup = try BackupManager.decode(jsonString: emptyJson)
        XCTAssertTrue(emptyBackup.hotkeys.isEmpty)
    }

    func testApplyForwardsHotkeysToInjectedApplier() throws {
        let bindings = ["switchRight": "encoded-right"]
        let json = try BackupManager.encode(store: store, hotkeys: bindings)
        let backup = try BackupManager.decode(jsonString: json)

        var received = [String: String]()
        BackupManager.apply(backup, to: store) {
            received = $0
        }

        XCTAssertEqual(received, bindings)
    }

    func testUpdaterSettingsRoundTripAndAreOmittedWithoutAnUpdater() throws {
        let updater = StubUpdaterSettings(checks: false, downloads: true)

        let json = try BackupManager.encode(store: store, updaterSettings: updater)
        let backup = try BackupManager.decode(jsonString: json)
        XCTAssertFalse(try XCTUnwrap(backup.settings.automaticallyChecksForUpdates))
        XCTAssertTrue(try XCTUnwrap(backup.settings.automaticallyDownloadsUpdates))

        let bareJson = try BackupManager.encode(store: store)
        XCTAssertFalse(bareJson.contains("automaticallyChecksForUpdates"))
        XCTAssertFalse(bareJson.contains("automaticallyDownloadsUpdates"))
        let bareBackup = try BackupManager.decode(jsonString: bareJson)
        XCTAssertNil(bareBackup.settings.automaticallyChecksForUpdates)
        XCTAssertNil(bareBackup.settings.automaticallyDownloadsUpdates)
    }

    func testApplyRestoresUpdaterSettingsAndLeavesThemWhenAbsent() throws {
        let updater = StubUpdaterSettings(checks: true, downloads: false)
        let json = try BackupManager.encode(
            store: store,
            updaterSettings: StubUpdaterSettings(checks: false, downloads: true)
        )

        try BackupManager.apply(BackupManager.decode(jsonString: json), to: store, updaterSettings: updater)
        XCTAssertFalse(updater.automaticallyChecksForUpdates)
        XCTAssertTrue(updater.automaticallyDownloadsUpdates)

        // A backup from a version without the keys keeps the live values
        let legacy = try BackupManager.decode(jsonString: BackupManager.encode(store: store))
        BackupManager.apply(legacy, to: store, updaterSettings: updater)
        XCTAssertFalse(updater.automaticallyChecksForUpdates)
        XCTAssertTrue(updater.automaticallyDownloadsUpdates)
    }

    func testApplyWithOneUpdaterSettingLeavesTheOtherAlone() throws {
        let updater = StubUpdaterSettings(checks: true, downloads: true)
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": { "automaticallyChecksForUpdates": false }
        }
        """

        try BackupManager.apply(BackupManager.decode(jsonString: json), to: store, updaterSettings: updater)

        XCTAssertFalse(updater.automaticallyChecksForUpdates)
        XCTAssertTrue(updater.automaticallyDownloadsUpdates)
    }

    func testClickToSwitchRoundTripsOffAndUnset() throws {
        store.clickToSwitchSpaces = false
        let offJson = try BackupManager.encode(store: store)

        store.clickToSwitchSpacesChoice = nil
        let unsetJson = try BackupManager.encode(store: store)
        XCTAssertFalse(unsetJson.contains("clickToSwitchSpaces"))

        try BackupManager.apply(BackupManager.decode(jsonString: offJson), to: store)
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))

        // An unset backup keeps the first left click able to enable it
        try BackupManager.apply(BackupManager.decode(jsonString: unsetJson), to: store)
        XCTAssertNil(store.clickToSwitchSpacesChoice)
    }

    func testEncodeCoversEveryScalarDefaultsKey() throws {
        // separatorColor and clickToSwitchSpaces are optional in the JSON and
        // omitted when nil
        store.separatorColor = .systemRed
        store.clickToSwitchSpaces = true

        let json = try BackupManager.encode(store: store)
        let data = try XCTUnwrap(json.data(using: .utf8))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let settings = try XCTUnwrap(root["settings"] as? [String: Any])

        // Per-space and per-display dictionaries travel via spacePreferences and
        // displaySpacePreferences rather than the settings object. A pending
        // update is runtime state, so restoring a backup never revives one, and
        // hidden Spaces are identified by values that only mean something here
        let scalarKeys = KeySpecs.allKeyNames.filter {
            !$0.hasPrefix("space") && !$0.hasPrefix("displaySpace")
        }
        let expected = scalarKeys.subtracting([KeySpecs.availableUpdateVersion.name, KeySpecs.hiddenSpaces.name])
        let missing = expected.subtracting(settings.keys)
        XCTAssertTrue(
            missing.isEmpty,
            "Keys missing from backup: \(missing.sorted()). Add them to BackupSettings and BackupManager.encode/apply."
        )
    }

    func testApplyRestoresScrollHapticAndWrapAround() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "scrollHapticFeedback": true,
                "scrollHapticIntensity": 6,
                "scrollWrapAround": true
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertTrue(store.scrollHapticFeedback)
        XCTAssertEqual(store.scrollHapticIntensity, 6)
        XCTAssertTrue(store.scrollWrapAround)
    }

    func testDecodeInvalidJSONThrows() {
        let invalidJSON = "{ invalid json }"
        XCTAssertThrowsError(try BackupManager.decode(jsonString: invalidJSON)) { error in
            XCTAssertTrue(error is BackupError)
        }
    }

    func testDecodeEmptyStringThrows() {
        XCTAssertThrowsError(try BackupManager.decode(jsonString: "")) { error in
            XCTAssertTrue(error is BackupError)
        }
    }

    // MARK: - Apply Tests

    func testApplyUpdatesGlobalSettings() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": true,
                "dimInactiveSpaces": true,
                "hideEmptySpaces": true,
                "hideFullscreenApps": true,
                "hideSingleSpace": true,
                "horizontalScrollEnabled": true,
                "invertHorizontalScroll": true,
                "invertVerticalScroll": true,
                "launchAtLogin": true,
                "localSpaceNumbers": true,
                "scrollSensitivity": 175.0,
                "showAllDisplays": true,
                "showAllSpaces": true,
                "sizeScale": 75.0,
                "soundName": "Blow",
                "uniqueIconsPerDisplay": true,
                "verticalScrollEnabled": true
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertTrue(store.clickToSwitchSpaces)
        XCTAssertEqual(store.inactiveSpaceOpacity, Layout.defaultInactiveSpaceOpacity)
        XCTAssertTrue(store.hideEmptySpaces)
        XCTAssertTrue(store.hideFullscreenApps)
        XCTAssertEqual(store.minimumSpacesPerDisplay, 2)
        XCTAssertFalse(store.keepOneIconVisible)
        XCTAssertTrue(store.horizontalScrollEnabled)
        XCTAssertTrue(store.invertHorizontalScroll)
        XCTAssertTrue(store.invertVerticalScroll)
        XCTAssertTrue(store.localSpaceNumbers)
        XCTAssertTrue(store.showAllDisplays)
        XCTAssertTrue(store.showAllSpaces)
        XCTAssertEqual(store.sizeScale, 75.0)
        XCTAssertEqual(store.scrollSensitivity, 175.0)
        XCTAssertEqual(store.soundName, "Blow")
        XCTAssertTrue(store.verticalScrollEnabled)
    }

    func testMinimumSpacesBackupRoundTrip() throws {
        store.minimumSpacesPerDisplay = 3
        store.keepOneIconVisible = false
        store.countFullscreenApps = true
        let json = try BackupManager.encode(store: store)
        XCTAssertFalse(json.contains("\"hideSingleSpace\""))
        let backup = try BackupManager.decode(jsonString: json)
        store.minimumSpacesPerDisplay = 1
        store.keepOneIconVisible = true
        store.countFullscreenApps = false
        BackupManager.apply(backup, to: store)
        XCTAssertTrue(store.countFullscreenApps)
        XCTAssertEqual(store.minimumSpacesPerDisplay, 3)
        XCTAssertFalse(store.keepOneIconVisible)
    }

    func testApplyClampsOutOfRangeSettings() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "inactiveSpaceOpacity": -50.0,
                "hideSingleSpace": true,
                "minimumSpacesPerDisplay": 88,
                "sizeScale": 99999.0,
                "paddingScale": -50.0,
                "scrollSensitivity": 99999.0
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(store.sizeScale, Layout.sizeScaleRange.upperBound)
        XCTAssertEqual(store.inactiveSpaceOpacity, Layout.inactiveSpaceOpacityRange.lowerBound)
        XCTAssertEqual(store.minimumSpacesPerDisplay, Layout.minimumSpacesPerDisplayRange.upperBound)
        XCTAssertEqual(store.paddingScale, Layout.paddingScaleRange.lowerBound)
        XCTAssertEqual(store.scrollSensitivity, Layout.scrollSensitivityRange.upperBound)
    }

    func testApplyUpdatesSpacePreferences() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": false,
                "dimInactiveSpaces": false,
                "hideEmptySpaces": false,
                "hideFullscreenApps": false,
                "hideSingleSpace": false,
                "launchAtLogin": false,
                "localSpaceNumbers": false,
                "showAllDisplays": false,
                "showAllSpaces": false,
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": false
            },
            "spacePreferences": {
                "colors": {
                    "1": {
                        "foreground": {"red": 1.0, "green": 0.0, "blue": 0.0, "alpha": 1.0},
                        "background": {"red": 0.0, "green": 0.0, "blue": 1.0, "alpha": 1.0}
                    }
                },
                "fonts": {},
                "iconStyles": {"1": "circle", "2": "hexagon"},
                "skinTones": {"1": 1},
                "symbols": {"1": "star.fill"}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(store.spaceColors.count, 1)
        XCTAssertNotNil(store.spaceColors[1])
        XCTAssertEqual(store.spaceIconStyles[1], .circle)
        XCTAssertEqual(store.spaceIconStyles[2], .hexagon)
        XCTAssertEqual(store.spaceSkinTones[1], .light)
        XCTAssertEqual(store.spaceSymbols[1], "star.fill")
    }

    func testApplyUpdatesDisplaySpacePreferences() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": false,
                "dimInactiveSpaces": false,
                "hideEmptySpaces": false,
                "hideFullscreenApps": false,
                "hideSingleSpace": false,
                "launchAtLogin": false,
                "localSpaceNumbers": false,
                "showAllDisplays": false,
                "showAllSpaces": false,
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": true
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {
                "Display1": {
                    "colors": {},
                    "fonts": {},
                    "iconStyles": {"1": "triangle"},
                    "skinTones": {},
                    "symbols": {"1": "moon.fill"}
                },
                "Display2": {
                    "colors": {},
                    "fonts": {},
                    "iconStyles": {"1": "square"},
                    "skinTones": {},
                    "symbols": {}
                }
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(store.displaySpaceIconStyles["Display1"]?[1], .triangle)
        XCTAssertEqual(store.displaySpaceSymbols["Display1"]?[1], "moon.fill")
        XCTAssertEqual(store.displaySpaceIconStyles["Display2"]?[1], .square)
    }

    func testApplyLegacyBackupWithToggleOffDiscardsPerDisplayData() throws {
        // The legacy flag marks the backup's per-display maps as dead data
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": false
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {"2": "hexagon"},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {
                "Display1": {
                    "colors": {},
                    "fonts": {},
                    "iconStyles": {"1": "triangle"},
                    "skinTones": {},
                    "symbols": {}
                }
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertTrue(store.displaySpaceIconStyles.isEmpty)
        XCTAssertEqual(store.spaceIconStyles[2], .hexagon)
    }

    func testApplyLegacyBackupWithToggleOnKeepsTemplateSharedDataOnly() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": true
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {"0": "circle", "2": "hexagon"},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {
                "Display1": {
                    "colors": {},
                    "fonts": {},
                    "iconStyles": {"1": "triangle"},
                    "skinTones": {},
                    "symbols": {}
                }
            }
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(store.spaceIconStyles, [0: .circle])
        XCTAssertEqual(store.displaySpaceIconStyles["Display1"]?[1], .triangle)
    }

    func testApplyPostsNotification() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": false,
                "dimInactiveSpaces": false,
                "hideEmptySpaces": false,
                "hideFullscreenApps": false,
                "hideSingleSpace": false,
                "launchAtLogin": false,
                "localSpaceNumbers": false,
                "showAllDisplays": false,
                "showAllSpaces": false,
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": false
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)

        let expectation = expectation(forNotification: .backupImported, object: nil)
        BackupManager.apply(backup, to: store)

        wait(for: [expectation], timeout: 1.0)
    }

    func testApplySeparatorColor() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {
                "clickToSwitchSpaces": false,
                "dimInactiveSpaces": false,
                "hideEmptySpaces": false,
                "hideFullscreenApps": false,
                "hideSingleSpace": false,
                "launchAtLogin": false,
                "localSpaceNumbers": false,
                "separatorColor": {"red": 0.5, "green": 0.5, "blue": 0.5, "alpha": 1.0},
                "showAllDisplays": false,
                "showAllSpaces": false,
                "sizeScale": 100.0,
                "soundName": "",
                "uniqueIconsPerDisplay": false
            },
            "spacePreferences": {
                "colors": {},
                "fonts": {},
                "iconStyles": {},
                "skinTones": {},
                "symbols": {}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertNotNil(store.separatorColor)
        XCTAssertEqual(Double(store.separatorColor?.redComponent ?? 0), 0.5, accuracy: 0.001)
    }

    // MARK: - File Operations Tests

    func testSeparatorStyleRoundTrip() throws {
        store.separatorStyle = .middleDot

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertEqual(store.separatorStyle, .line)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertEqual(store.separatorStyle, .middleDot)
    }

    func testDisplayOrderRoundTrip() throws {
        store.displayOrder = .physical
        store.preserveSystemSpaceNumbers = true

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertEqual(store.displayOrder, .system)
        XCTAssertFalse(store.preserveSystemSpaceNumbers)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertEqual(store.displayOrder, .physical)
        XCTAssertTrue(store.preserveSystemSpaceNumbers)
    }

    func testScreenOrderNumberingRoundTrip() throws {
        store.screenOrderNumbering = true

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertFalse(store.screenOrderNumbering)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertTrue(store.screenOrderNumbering)
    }

    func testSpacePickerRoundTrip() throws {
        store.spacePickerEmptyIndicator = .dash
        store.spacePickerMaxAppIcons = 8
        store.spacePickerStyle = .both

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertEqual(store.spacePickerEmptyIndicator, .text)
        XCTAssertEqual(store.spacePickerMaxAppIcons, Layout.defaultSpacePickerMaxAppIcons)
        XCTAssertEqual(store.spacePickerStyle, .icons)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertEqual(store.spacePickerEmptyIndicator, .dash)
        XCTAssertEqual(store.spacePickerMaxAppIcons, 8)
        XCTAssertEqual(store.spacePickerStyle, .both)
    }

    func testSpacePickerWithoutAppIconsRestoresAsName() throws {
        let json = try BackupManager.encode(store: store)

        for (saved, expected) in [
            ("icons", SpacePickerStyle.name), ("both", .name), ("name", .name), ("none", .none),
        ] {
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            )
            var settings = try XCTUnwrap(object["settings"] as? [String: Any])
            settings["spacePickerMaxAppIcons"] = 0
            settings["spacePickerStyle"] = saved
            object["settings"] = settings
            let mangled = try JSONSerialization.data(withJSONObject: object)

            let backup = try BackupManager.decode(jsonString: XCTUnwrap(String(bytes: mangled, encoding: .utf8)))
            BackupManager.apply(backup, to: store)
            XCTAssertEqual(store.spacePickerStyle, expected)
            XCTAssertEqual(store.spacePickerMaxAppIcons, Layout.defaultSpacePickerMaxAppIcons)
        }
    }

    func testClickActionsRoundTrip() throws {
        store.leftClickAction = .closeSpace
        store.rightClickAction = .missionControl
        store.middleClickAction = .nothing
        store.confirmCloseSpace = false

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertEqual(store.leftClickAction, .switchSpace)
        XCTAssertEqual(store.rightClickAction, .showMenu)
        XCTAssertEqual(store.middleClickAction, .missionControl)
        XCTAssertTrue(store.confirmCloseSpace)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertEqual(store.leftClickAction, .closeSpace)
        XCTAssertEqual(store.rightClickAction, .missionControl)
        XCTAssertEqual(store.middleClickAction, .nothing)
        XCTAssertFalse(store.confirmCloseSpace)
    }

    func testInstantSwipesRoundTrip() throws {
        XCTAssertTrue(store.instantSwipes)
        store.instantSwipes = false

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertTrue(store.instantSwipes)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertFalse(store.instantSwipes)
    }

    func testMissionControlLabelsRoundTrip() throws {
        store.showLabelsInMissionControl = false
        // Still off when the preferences are read afresh, as at the next launch
        XCTAssertFalse(DefaultsStore(suite: store.suite).showLabelsInMissionControl)

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertTrue(store.showLabelsInMissionControl)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)
        XCTAssertFalse(store.showLabelsInMissionControl)
    }

    func testSpacePickerEmptyIndicatorMissingOrUnknownValueFallsBack() throws {
        let json = try BackupManager.encode(store: store)

        for value in [nil, "bogus"] {
            store.spacePickerEmptyIndicator = .dash
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            )
            var settings = try XCTUnwrap(object["settings"] as? [String: Any])
            settings["spacePickerEmptyIndicator"] = value
            object["settings"] = settings
            let mangled = try JSONSerialization.data(withJSONObject: object)

            let backup = try BackupManager.decode(jsonString: XCTUnwrap(String(bytes: mangled, encoding: .utf8)))
            BackupManager.apply(backup, to: store)
            XCTAssertEqual(store.spacePickerEmptyIndicator, .text)
        }
    }

    func testSpacePickerStyleUnknownValueFallsBack() throws {
        store.spacePickerStyle = .both
        let json = try BackupManager.encode(store: store)
        store.resetAll()

        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        var settings = try XCTUnwrap(object["settings"] as? [String: Any])
        settings["spacePickerStyle"] = "bogus"
        object["settings"] = settings
        let mangled = try JSONSerialization.data(withJSONObject: object)

        let backup = try BackupManager.decode(jsonString: XCTUnwrap(String(bytes: mangled, encoding: .utf8)))
        BackupManager.apply(backup, to: store)
        XCTAssertEqual(store.spacePickerStyle, .icons)
    }

    func testExportAndLoadRoundTrip() async throws {
        // Set up some settings
        store.showAllSpaces = true
        store.inactiveSpaceOpacity = 72
        store.sizeScale = 85.0
        store.horizontalScrollEnabled = true
        store.invertHorizontalScroll = true
        store.invertVerticalScroll = true
        store.scrollSensitivity = 150.0
        store.soundName = "TestSound"
        store.verticalScrollEnabled = true
        store.spaceColors = [1: SpaceColors(foreground: .red, background: .blue)]
        store.spaceIconStyles = [1: .circle, 2: .hexagon]
        store.spaceSymbols = [1: "star.fill"]

        // Export to temp file
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_backup.json")

        // Clean up any existing file
        try? FileManager.default.removeItem(at: tempURL)

        try BackupManager.export(to: tempURL, store: store)

        // Verify file exists
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempURL.path))

        // Reset store
        store.resetAll()
        XCTAssertFalse(store.showAllSpaces)
        XCTAssertEqual(store.sizeScale, Layout.defaultSizeScale)

        // Load from file
        try await BackupManager.load(from: tempURL, store: store)

        // Verify settings restored
        XCTAssertTrue(store.showAllSpaces)
        XCTAssertEqual(store.inactiveSpaceOpacity, 72)
        XCTAssertEqual(store.sizeScale, 85.0)
        XCTAssertTrue(store.horizontalScrollEnabled)
        XCTAssertTrue(store.invertHorizontalScroll)
        XCTAssertTrue(store.invertVerticalScroll)
        XCTAssertEqual(store.scrollSensitivity, 150.0)
        XCTAssertEqual(store.soundName, "TestSound")
        XCTAssertTrue(store.verticalScrollEnabled)
        XCTAssertEqual(store.spaceIconStyles[1], .circle)
        XCTAssertEqual(store.spaceIconStyles[2], .hexagon)
        XCTAssertEqual(store.spaceSymbols[1], "star.fill")

        // Clean up
        try? FileManager.default.removeItem(at: tempURL)
    }

    func testSpaceSoundsRoundTrip() throws {
        store.soundName = "Glass"
        store.spaceSounds = [2: "Pop", 3: ""]
        store.displaySpaceSounds = ["Display1": [1: "Blow"]]

        let json = try BackupManager.encode(store: store)
        store.resetAll()
        XCTAssertTrue(store.spaceSounds.isEmpty)

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(store.soundName, "Glass")
        XCTAssertEqual(store.spaceSounds[2], "Pop")
        XCTAssertEqual(store.spaceSounds[3], "")
        XCTAssertEqual(store.displaySpaceSounds["Display1"]?[1], "Blow")
    }

    func testLegacyBackupWithoutSoundsDecodesEmpty() throws {
        let json = """
        {
            "bundleId": "io.gechr.WhichSpace",
            "version": "1.0.0",
            "settings": {},
            "spacePreferences": {
                "labels": {"1": "Work"}
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertTrue(store.spaceSounds.isEmpty)
        XCTAssertTrue(store.displaySpaceSounds.isEmpty)
        XCTAssertEqual(store.spaceLabels[1], "Work")
    }

    func testLoadFromNonexistentFileThrows() async throws {
        let fakeURL = URL(fileURLWithPath: "/nonexistent/path/settings.json")
        do {
            try await BackupManager.load(from: fakeURL, store: store)
            XCTFail("Missing backup was accepted")
        } catch BackupError.fileReadFailed {
            return
        }
    }

    func testLoadFromInvalidJSONThrows() async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("invalid_backup.json")

        try "{ invalid json }".write(to: tempURL, atomically: true, encoding: .utf8)

        defer { try? FileManager.default.removeItem(at: tempURL) }
        do {
            try await BackupManager.load(from: tempURL, store: store)
            XCTFail("Invalid JSON was accepted")
        } catch BackupError.decodingFailed {
            return
        }
    }

    func testExportOnlyConfirmsReplacement() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let login = StubLaunchAtLoginProvider()
        store.showAllSpaces = false
        try BackupManager.export(to: url, store: store, launchAtLogin: login) {
            XCTFail("Creating a backup prompted for replacement")
            return false
        }
        let original = try Data(contentsOf: url)
        store.showAllSpaces = true

        var prompts = 0
        for allow in [false, true] {
            try BackupManager.export(to: url, store: store, launchAtLogin: login) {
                prompts += 1
                return allow
            }
            let data = try Data(contentsOf: url)
            XCTAssertEqual(try JSONDecoder().decode(Backup.self, from: data).settings.showAllSpaces, allow)
            if !allow {
                XCTAssertEqual(data, original)
            }
        }
        XCTAssertEqual(prompts, 2)
    }

    // MARK: - Default Filename Test

    func testDefaultFilename() {
        XCTAssertEqual(BackupManager.defaultFilename, "WhichSpaceSettings.json")
    }

    // MARK: - Combined Symbol Layout Tests

    func testEncodeApplyRoundTripPreservesSymbolLayout() throws {
        SpacePreferences.setLabel("Work", forSpace: 1, store: store)
        SpacePreferences.setSymbol("star.fill", forSpace: 1, store: store)
        SpacePreferences.setSymbolPosition(.right, forSpace: 1, store: store)
        SpacePreferences.setSymbolWrap(.outside, forSpace: 1, store: store)
        SpacePreferences.setSymbolGap(7.0, forSpace: 1, store: store)
        SpacePreferences.setColors(
            SpaceColors(foreground: .red, background: .blue, symbol: .green),
            forSpace: 1,
            store: store
        )

        let json = try BackupManager.encode(store: store)
        SpacePreferences.clearAll(store: store)
        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(SpacePreferences.label(forSpace: 1, store: store), "Work")
        XCTAssertEqual(SpacePreferences.symbol(forSpace: 1, store: store), "star.fill")
        XCTAssertEqual(SpacePreferences.symbolPosition(forSpace: 1, store: store), .right)
        XCTAssertEqual(SpacePreferences.symbolWrap(forSpace: 1, store: store), .outside)
        XCTAssertEqual(SpacePreferences.symbolGap(forSpace: 1, store: store), 7.0)
        XCTAssertNotNil(SpacePreferences.colors(forSpace: 1, store: store)?.symbol)
    }

    func testLegacyBackupWithoutSymbolLayoutFieldsImports() throws {
        let json = """
        {
            "bundleId": "com.test.app",
            "version": "1.0.0",
            "settings": {},
            "spacePreferences": {
                "labels": { "1": "Work" },
                "symbols": { "1": "star.fill" }
            },
            "displaySpacePreferences": {}
        }
        """

        let backup = try BackupManager.decode(jsonString: json)
        BackupManager.apply(backup, to: store)

        XCTAssertEqual(SpacePreferences.label(forSpace: 1, store: store), "Work")
        XCTAssertEqual(SpacePreferences.symbol(forSpace: 1, store: store), "star.fill")
        XCTAssertNil(SpacePreferences.symbolPosition(forSpace: 1, store: store))
        XCTAssertNil(SpacePreferences.symbolWrap(forSpace: 1, store: store))
        XCTAssertNil(SpacePreferences.symbolGap(forSpace: 1, store: store))
    }
    // swiftlint:enable line_length
}
