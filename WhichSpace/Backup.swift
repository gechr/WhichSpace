import AppKit
import Defaults

// MARK: - Backup

/// Represents the complete WhichSpace configuration for import/export.
struct Backup: Codable {
    let bundleId: String
    let version: String
    let settings: BackupSettings
    let spacePreferences: BackupSpacePreferences
    let displaySpacePreferences: [String: BackupSpacePreferences]
    /// Recorded hotkeys as name to encoded shortcut; empty when none were
    /// recorded, and omitted from the JSON in that case
    let hotkeys: [String: String]

    private enum CodingKeys: String, CodingKey {
        case bundleId, version, settings, spacePreferences, displaySpacePreferences, hotkeys
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bundleId, forKey: .bundleId)
        try container.encode(version, forKey: .version)
        try container.encode(settings, forKey: .settings)
        if !spacePreferences.isEmpty {
            try container.encode(spacePreferences, forKey: .spacePreferences)
        }
        let nonEmpty = displaySpacePreferences.filter { !$0.value.isEmpty }
        if !nonEmpty.isEmpty {
            try container.encode(nonEmpty, forKey: .displaySpacePreferences)
        }
        if !hotkeys.isEmpty {
            try container.encode(hotkeys, forKey: .hotkeys)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bundleId = try container.decode(String.self, forKey: .bundleId)
        version = try container.decode(String.self, forKey: .version)
        settings = try container.decode(BackupSettings.self, forKey: .settings)
        spacePreferences = try container.decodeIfPresent(BackupSpacePreferences.self, forKey: .spacePreferences)
            ?? BackupSpacePreferences()
        displaySpacePreferences = try container.decodeIfPresent(
            [String: BackupSpacePreferences].self,
            forKey: .displaySpacePreferences
        ) ?? [:]
        hotkeys = try container.decodeIfPresent([String: String].self, forKey: .hotkeys) ?? [:]
    }

    init(
        bundleId: String,
        version: String,
        settings: BackupSettings,
        spacePreferences: BackupSpacePreferences,
        displaySpacePreferences: [String: BackupSpacePreferences],
        hotkeys: [String: String] = [:]
    ) {
        self.bundleId = bundleId
        self.version = version
        self.settings = settings
        self.spacePreferences = spacePreferences
        self.displaySpacePreferences = displaySpacePreferences
        self.hotkeys = hotkeys
    }
}

// MARK: - BackupSettings

/// Global settings that apply to the entire app.
struct BackupSettings: Codable {
    /// Sparkle's update preferences; nil when the exporter had no updater or
    /// the backup predates them. Omitted from the JSON when nil, and left
    /// untouched on import when absent.
    // swiftlint:disable:next discouraged_optional_boolean
    var automaticallyChecksForUpdates: Bool?
    // swiftlint:disable:next discouraged_optional_boolean
    var automaticallyDownloadsUpdates: Bool?
    var classicSpaceSwitching: Bool
    /// Absent when nothing has set it, so a restore keeps the first-click enable
    // swiftlint:disable:next discouraged_optional_boolean
    var clickToSwitchSpaces: Bool?
    var confirmCloseSpace: Bool
    /// Decode-only compatibility with backups exported before opacity was adjustable.
    // swiftlint:disable:next discouraged_optional_boolean
    private var dimInactiveSpaces: Bool?
    var inactiveSpaceOpacity: Double
    var displayOrder: String?
    var emojiPickerSkinTone: Int
    var fullscreenIconStyle: String?
    var hideEmptySpaces: Bool
    var hideFullscreenApps: Bool
    // Decode-only compatibility with the former toggle.
    // swiftlint:disable:next discouraged_optional_boolean
    private var hideSingleSpace: Bool?
    var countFullscreenApps: Bool
    var keepOneIconVisible: Bool
    var minimumSpacesPerDisplay: Int
    var horizontalScrollEnabled: Bool
    var hotkeysMoveSkipEmptySpaces: Bool
    var hotkeysSendSkipEmptySpaces: Bool
    var hotkeysSkipEmptySpaces: Bool
    var includeNightlyUpdates: Bool
    var instantSwipes: Bool
    var invertHorizontalScroll: Bool
    var invertVerticalScroll: Bool
    var launchAtLogin: Bool
    var leftClickAction: String?
    var localSpaceNumbers: Bool
    var middleClickAction: String?
    var moveApplicationAlertSuppress: Bool
    var paddingScale: Double?
    var preserveSystemSpaceNumbers: Bool
    var rightClickAction: String?
    var screenOrderNumbering: Bool
    var scrollHapticFeedback: Bool
    var scrollHapticIntensity: Int
    var scrollSensitivity: Double
    var scrollWrapAround: Bool
    var separatorColor: CodableColor?
    var separatorStyle: String?
    var showAllDisplays: Bool
    var showAllSpaces: Bool
    var showLabelsInMissionControl: Bool
    var shrinkIconToFit: Bool
    var sizeScale: Double
    var soundName: String
    var spacePickerEmptyIndicator: String?
    var spacePickerMaxAppIcons: Int
    var spacePickerStyle: String?
    /// Present only in backups from versions with the per-display toggle;
    /// nil means both preference families are live data. Never encoded -
    /// the synthesized encoder omits nil optionals.
    // swiftlint:disable:next discouraged_optional_boolean
    var uniqueIconsPerDisplay: Bool?
    var verticalScrollEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case automaticallyChecksForUpdates, automaticallyDownloadsUpdates
        case classicSpaceSwitching
        case clickToSwitchSpaces, confirmCloseSpace, dimInactiveSpaces, displayOrder, emojiPickerSkinTone
        case fullscreenIconStyle
        case hideEmptySpaces
        case hideFullscreenApps, hideSingleSpace, horizontalScrollEnabled
        case hotkeysMoveSkipEmptySpaces, hotkeysSendSkipEmptySpaces, hotkeysSkipEmptySpaces
        case includeNightlyUpdates, instantSwipes
        case invertHorizontalScroll, invertVerticalScroll, launchAtLogin, leftClickAction, localSpaceNumbers
        case middleClickAction, rightClickAction
        case countFullscreenApps, inactiveSpaceOpacity, keepOneIconVisible, minimumSpacesPerDisplay
        // Raw value matches the legacy stored defaults key
        case moveApplicationAlertSuppress = "moveToApplicationsFolderAlertSuppress"
        case paddingScale
        case preserveSystemSpaceNumbers
        case screenOrderNumbering
        case scrollHapticFeedback, scrollHapticIntensity, scrollSensitivity, scrollWrapAround
        case separatorColor, separatorStyle, showAllDisplays, showAllSpaces, shrinkIconToFit
        case showLabelsInMissionControl
        case sizeScale, soundName, spacePickerEmptyIndicator, spacePickerMaxAppIcons, spacePickerStyle
        case uniqueIconsPerDisplay
        case verticalScrollEnabled
    }

    /// Tolerates missing keys so backups exported by older app versions still import.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        automaticallyChecksForUpdates = try container.decodeIfPresent(
            Bool.self, forKey: .automaticallyChecksForUpdates
        )
        automaticallyDownloadsUpdates = try container.decodeIfPresent(
            Bool.self, forKey: .automaticallyDownloadsUpdates
        )
        classicSpaceSwitching = try container.decodeIfPresent(Bool.self, forKey: .classicSpaceSwitching) ?? false
        clickToSwitchSpaces = try container.decodeIfPresent(Bool.self, forKey: .clickToSwitchSpaces)
        confirmCloseSpace = try container.decodeIfPresent(Bool.self, forKey: .confirmCloseSpace) ?? true
        dimInactiveSpaces = nil
        let legacyDimInactiveSpaces = try container.decodeIfPresent(Bool.self, forKey: .dimInactiveSpaces)
        inactiveSpaceOpacity = try container.decodeIfPresent(Double.self, forKey: .inactiveSpaceOpacity)
            ?? (legacyDimInactiveSpaces == false ? 100 : Layout.defaultInactiveSpaceOpacity)
        displayOrder = try container.decodeIfPresent(String.self, forKey: .displayOrder)
        emojiPickerSkinTone = try container.decodeIfPresent(Int.self, forKey: .emojiPickerSkinTone)
            ?? SkinTone.default.rawValue
        fullscreenIconStyle = try container.decodeIfPresent(String.self, forKey: .fullscreenIconStyle)
        hideEmptySpaces = try container.decodeIfPresent(Bool.self, forKey: .hideEmptySpaces) ?? false
        hideFullscreenApps = try container.decodeIfPresent(Bool.self, forKey: .hideFullscreenApps) ?? false
        countFullscreenApps = try container.decodeIfPresent(Bool.self, forKey: .countFullscreenApps) ?? false
        let hidSingleSpace = try container.decodeIfPresent(Bool.self, forKey: .hideSingleSpace) == true
        minimumSpacesPerDisplay = try container.decodeIfPresent(Int.self, forKey: .minimumSpacesPerDisplay)
            ?? (hidSingleSpace ? 2 : 1)
        keepOneIconVisible = try container.decodeIfPresent(Bool.self, forKey: .keepOneIconVisible) ?? !hidSingleSpace
        horizontalScrollEnabled = try container.decodeIfPresent(Bool.self, forKey: .horizontalScrollEnabled) ?? false
        hotkeysMoveSkipEmptySpaces = try container
            .decodeIfPresent(Bool.self, forKey: .hotkeysMoveSkipEmptySpaces) ?? false
        hotkeysSendSkipEmptySpaces = try container
            .decodeIfPresent(Bool.self, forKey: .hotkeysSendSkipEmptySpaces) ?? false
        hotkeysSkipEmptySpaces = try container.decodeIfPresent(Bool.self, forKey: .hotkeysSkipEmptySpaces) ?? false
        includeNightlyUpdates = try container.decodeIfPresent(Bool.self, forKey: .includeNightlyUpdates) ?? false
        instantSwipes = try container.decodeIfPresent(Bool.self, forKey: .instantSwipes) ?? true
        invertHorizontalScroll = try container.decodeIfPresent(Bool.self, forKey: .invertHorizontalScroll) ?? false
        invertVerticalScroll = try container.decodeIfPresent(Bool.self, forKey: .invertVerticalScroll) ?? false
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        localSpaceNumbers = try container.decodeIfPresent(Bool.self, forKey: .localSpaceNumbers) ?? false
        leftClickAction = try container.decodeIfPresent(String.self, forKey: .leftClickAction)
        middleClickAction = try container.decodeIfPresent(String.self, forKey: .middleClickAction)
        rightClickAction = try container.decodeIfPresent(String.self, forKey: .rightClickAction)
        moveApplicationAlertSuppress = try container.decodeIfPresent(
            Bool.self, forKey: .moveApplicationAlertSuppress
        ) ?? false
        paddingScale = try container.decodeIfPresent(Double.self, forKey: .paddingScale)
        preserveSystemSpaceNumbers = try container.decodeIfPresent(
            Bool.self, forKey: .preserveSystemSpaceNumbers
        ) ?? false
        screenOrderNumbering = try container.decodeIfPresent(Bool.self, forKey: .screenOrderNumbering) ?? false
        scrollHapticFeedback = try container.decodeIfPresent(Bool.self, forKey: .scrollHapticFeedback) ?? false
        scrollHapticIntensity = try container.decodeIfPresent(Int.self, forKey: .scrollHapticIntensity)
            ?? Layout.defaultScrollHapticIntensity
        scrollSensitivity = try container.decodeIfPresent(Double.self, forKey: .scrollSensitivity)
            ?? Layout.defaultScrollSensitivity
        scrollWrapAround = try container.decodeIfPresent(Bool.self, forKey: .scrollWrapAround) ?? false
        separatorColor = try container.decodeIfPresent(CodableColor.self, forKey: .separatorColor)
        separatorStyle = try container.decodeIfPresent(String.self, forKey: .separatorStyle)
        showAllDisplays = try container.decodeIfPresent(Bool.self, forKey: .showAllDisplays) ?? false
        showAllSpaces = try container.decodeIfPresent(Bool.self, forKey: .showAllSpaces) ?? false
        showLabelsInMissionControl = try container.decodeIfPresent(
            Bool.self, forKey: .showLabelsInMissionControl
        ) ?? true
        shrinkIconToFit = try container.decodeIfPresent(Bool.self, forKey: .shrinkIconToFit) ?? false
        sizeScale = try container.decodeIfPresent(Double.self, forKey: .sizeScale) ?? Layout.defaultSizeScale
        soundName = try container.decodeIfPresent(String.self, forKey: .soundName) ?? ""
        spacePickerEmptyIndicator = try container.decodeIfPresent(String.self, forKey: .spacePickerEmptyIndicator)
        spacePickerMaxAppIcons = try container.decodeIfPresent(Int.self, forKey: .spacePickerMaxAppIcons)
            ?? Layout.defaultSpacePickerMaxAppIcons
        spacePickerStyle = try container.decodeIfPresent(String.self, forKey: .spacePickerStyle)
        uniqueIconsPerDisplay = try container.decodeIfPresent(Bool.self, forKey: .uniqueIconsPerDisplay)
        verticalScrollEnabled = try container.decodeIfPresent(Bool.self, forKey: .verticalScrollEnabled) ?? false
    }

    init(
        // swiftlint:disable:next discouraged_optional_boolean
        automaticallyChecksForUpdates: Bool? = nil,
        // swiftlint:disable:next discouraged_optional_boolean
        automaticallyDownloadsUpdates: Bool? = nil,
        classicSpaceSwitching: Bool,
        // swiftlint:disable:next discouraged_optional_boolean
        clickToSwitchSpaces: Bool?,
        confirmCloseSpace: Bool,
        inactiveSpaceOpacity: Double,
        displayOrder: String?,
        emojiPickerSkinTone: Int,
        fullscreenIconStyle: String?,
        hideEmptySpaces: Bool,
        hideFullscreenApps: Bool,
        countFullscreenApps: Bool,
        keepOneIconVisible: Bool,
        minimumSpacesPerDisplay: Int,
        horizontalScrollEnabled: Bool,
        hotkeysMoveSkipEmptySpaces: Bool,
        hotkeysSendSkipEmptySpaces: Bool,
        hotkeysSkipEmptySpaces: Bool,
        includeNightlyUpdates: Bool,
        instantSwipes: Bool,
        invertHorizontalScroll: Bool,
        invertVerticalScroll: Bool,
        launchAtLogin: Bool,
        leftClickAction: String?,
        localSpaceNumbers: Bool,
        middleClickAction: String?,
        moveApplicationAlertSuppress: Bool,
        paddingScale: Double?,
        preserveSystemSpaceNumbers: Bool,
        rightClickAction: String?,
        screenOrderNumbering: Bool,
        scrollHapticFeedback: Bool,
        scrollHapticIntensity: Int,
        scrollSensitivity: Double,
        scrollWrapAround: Bool,
        separatorColor: CodableColor?,
        separatorStyle: String?,
        showAllDisplays: Bool,
        showAllSpaces: Bool,
        showLabelsInMissionControl: Bool,
        shrinkIconToFit: Bool,
        sizeScale: Double,
        soundName: String,
        spacePickerEmptyIndicator: String?,
        spacePickerMaxAppIcons: Int,
        spacePickerStyle: String?,
        verticalScrollEnabled: Bool
    ) {
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = automaticallyDownloadsUpdates
        self.classicSpaceSwitching = classicSpaceSwitching
        self.clickToSwitchSpaces = clickToSwitchSpaces
        self.confirmCloseSpace = confirmCloseSpace
        dimInactiveSpaces = nil
        self.inactiveSpaceOpacity = inactiveSpaceOpacity
        self.displayOrder = displayOrder
        self.emojiPickerSkinTone = emojiPickerSkinTone
        self.fullscreenIconStyle = fullscreenIconStyle
        self.hideEmptySpaces = hideEmptySpaces
        self.hideFullscreenApps = hideFullscreenApps
        self.countFullscreenApps = countFullscreenApps
        self.keepOneIconVisible = keepOneIconVisible
        self.minimumSpacesPerDisplay = minimumSpacesPerDisplay
        self.horizontalScrollEnabled = horizontalScrollEnabled
        self.hotkeysMoveSkipEmptySpaces = hotkeysMoveSkipEmptySpaces
        self.hotkeysSendSkipEmptySpaces = hotkeysSendSkipEmptySpaces
        self.hotkeysSkipEmptySpaces = hotkeysSkipEmptySpaces
        self.includeNightlyUpdates = includeNightlyUpdates
        self.instantSwipes = instantSwipes
        self.invertHorizontalScroll = invertHorizontalScroll
        self.invertVerticalScroll = invertVerticalScroll
        self.launchAtLogin = launchAtLogin
        self.localSpaceNumbers = localSpaceNumbers
        self.leftClickAction = leftClickAction
        self.middleClickAction = middleClickAction
        self.rightClickAction = rightClickAction
        self.moveApplicationAlertSuppress = moveApplicationAlertSuppress
        self.paddingScale = paddingScale
        self.preserveSystemSpaceNumbers = preserveSystemSpaceNumbers
        self.screenOrderNumbering = screenOrderNumbering
        self.scrollHapticFeedback = scrollHapticFeedback
        self.scrollHapticIntensity = scrollHapticIntensity
        self.scrollSensitivity = scrollSensitivity
        self.scrollWrapAround = scrollWrapAround
        self.separatorColor = separatorColor
        self.separatorStyle = separatorStyle
        self.showAllDisplays = showAllDisplays
        self.showAllSpaces = showAllSpaces
        self.showLabelsInMissionControl = showLabelsInMissionControl
        self.shrinkIconToFit = shrinkIconToFit
        self.sizeScale = sizeScale
        self.soundName = soundName
        self.spacePickerEmptyIndicator = spacePickerEmptyIndicator
        self.spacePickerMaxAppIcons = spacePickerMaxAppIcons
        self.spacePickerStyle = spacePickerStyle
        self.verticalScrollEnabled = verticalScrollEnabled
    }
}

// MARK: - BackupSpacePreferences

/// Per-space preferences (badges, colors, styles, symbols, fonts, skin tones, sounds).
struct BackupSpacePreferences: Codable {
    var badges: [String: CodableBadge]
    var colors: [String: CodableSpaceColors]
    var fonts: [String: CodableSpaceFont]
    var iconStyles: [String: String]
    var labels: [String: String]
    var labelStyles: [String: String]
    var skinTones: [String: Int]
    var sounds: [String: String]
    var symbolGaps: [String: Double]
    var symbolPositions: [String: String]
    var symbols: [String: String]
    var symbolWraps: [String: String]

    private enum CodingKeys: String, CodingKey {
        case badges, colors, fonts, iconStyles, labels, labelStyles, skinTones, sounds,
             symbolGaps, symbolPositions, symbols, symbolWraps
    }

    var isEmpty: Bool {
        badges.isEmpty && colors.isEmpty && fonts.isEmpty && iconStyles.isEmpty
            && labels.isEmpty && labelStyles.isEmpty && skinTones.isEmpty && sounds.isEmpty
            && symbolGaps.isEmpty && symbolPositions.isEmpty && symbols.isEmpty && symbolWraps.isEmpty
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !badges.isEmpty {
            try container.encode(badges, forKey: .badges)
        }
        if !colors.isEmpty {
            try container.encode(colors, forKey: .colors)
        }
        if !fonts.isEmpty {
            try container.encode(fonts, forKey: .fonts)
        }
        if !iconStyles.isEmpty {
            try container.encode(iconStyles, forKey: .iconStyles)
        }
        if !labels.isEmpty {
            try container.encode(labels, forKey: .labels)
        }
        if !labelStyles.isEmpty {
            try container.encode(labelStyles, forKey: .labelStyles)
        }
        if !skinTones.isEmpty {
            try container.encode(skinTones, forKey: .skinTones)
        }
        if !sounds.isEmpty {
            try container.encode(sounds, forKey: .sounds)
        }
        if !symbolGaps.isEmpty {
            try container.encode(symbolGaps, forKey: .symbolGaps)
        }
        if !symbolPositions.isEmpty {
            try container.encode(symbolPositions, forKey: .symbolPositions)
        }
        if !symbols.isEmpty {
            try container.encode(symbols, forKey: .symbols)
        }
        if !symbolWraps.isEmpty {
            try container.encode(symbolWraps, forKey: .symbolWraps)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        badges = try container.decodeIfPresent([String: CodableBadge].self, forKey: .badges) ?? [:]
        colors = try container.decodeIfPresent([String: CodableSpaceColors].self, forKey: .colors) ?? [:]
        fonts = try container.decodeIfPresent([String: CodableSpaceFont].self, forKey: .fonts) ?? [:]
        iconStyles = try container.decodeIfPresent([String: String].self, forKey: .iconStyles) ?? [:]
        labels = try container.decodeIfPresent([String: String].self, forKey: .labels) ?? [:]
        labelStyles = try container.decodeIfPresent([String: String].self, forKey: .labelStyles) ?? [:]
        skinTones = try container.decodeIfPresent([String: Int].self, forKey: .skinTones) ?? [:]
        sounds = try container.decodeIfPresent([String: String].self, forKey: .sounds) ?? [:]
        symbolGaps = try container.decodeIfPresent([String: Double].self, forKey: .symbolGaps) ?? [:]
        symbolPositions = try container.decodeIfPresent([String: String].self, forKey: .symbolPositions) ?? [:]
        symbols = try container.decodeIfPresent([String: String].self, forKey: .symbols) ?? [:]
        symbolWraps = try container.decodeIfPresent([String: String].self, forKey: .symbolWraps) ?? [:]
    }

    init(
        badges: [Int: SpaceBadge] = [:],
        colors: [Int: SpaceColors] = [:],
        fonts: [Int: SpaceFont] = [:],
        iconStyles: [Int: IconStyle] = [:],
        labels: [Int: String] = [:],
        labelStyles: [Int: IconStyle] = [:],
        skinTones: [Int: SkinTone] = [:],
        sounds: [Int: String] = [:],
        symbolGaps: [Int: Double] = [:],
        symbolPositions: [Int: SymbolPosition] = [:],
        symbols: [Int: String] = [:],
        symbolWraps: [Int: SymbolWrap] = [:]
    ) {
        self.badges = badges.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = CodableBadge(from: pair.value)
        }
        self.colors = colors.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = CodableSpaceColors(from: pair.value)
        }
        self.fonts = fonts.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = CodableSpaceFont(from: pair.value)
        }
        self.iconStyles = iconStyles.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value.rawValue
        }
        self.labels = labels.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value
        }
        self.labelStyles = labelStyles.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value.rawValue
        }
        self.skinTones = skinTones.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value.rawValue
        }
        self.sounds = sounds.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value
        }
        self.symbolGaps = symbolGaps.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value
        }
        self.symbolPositions = symbolPositions.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value.rawValue
        }
        self.symbols = symbols.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value
        }
        self.symbolWraps = symbolWraps.reduce(into: [:]) { result, pair in
            result[String(pair.key)] = pair.value.rawValue
        }
    }

    private func convertDict<V, R>(_ dict: [String: V], transform: (V) -> R?) -> [Int: R] {
        dict.reduce(into: [:]) { result, pair in
            guard let key = Int(pair.key), let value = transform(pair.value) else {
                return
            }
            result[key] = value
        }
    }

    func toBadges() -> [Int: SpaceBadge] {
        convertDict(badges) { $0.toSpaceBadge() }
    }

    func toSpaceColors() -> [Int: SpaceColors] {
        convertDict(colors) { $0.toSpaceColors() }
    }

    func toSpaceFonts() -> [Int: SpaceFont] {
        convertDict(fonts) { $0.toSpaceFont() }
    }

    func toIconStyles() -> [Int: IconStyle] {
        convertDict(iconStyles) { IconStyle(rawValue: $0) }
    }

    func toLabels() -> [Int: String] {
        convertDict(labels) { $0 }
    }

    func toLabelStyles() -> [Int: IconStyle] {
        convertDict(labelStyles) { IconStyle(rawValue: $0) }
    }

    func toSkinTones() -> [Int: SkinTone] {
        convertDict(skinTones) { SkinTone(rawValue: $0) }
    }

    func toSounds() -> [Int: String] {
        convertDict(sounds) { $0 }
    }

    func toSymbolGaps() -> [Int: Double] {
        convertDict(symbolGaps) { $0.clamped(to: Layout.symbolGapScaleRange) }
    }

    func toSymbolPositions() -> [Int: SymbolPosition] {
        convertDict(symbolPositions) { SymbolPosition(rawValue: $0) }
    }

    func toSymbols() -> [Int: String] {
        convertDict(symbols) { $0 }
    }

    func toSymbolWraps() -> [Int: SymbolWrap] {
        convertDict(symbolWraps) { SymbolWrap(rawValue: $0) }
    }
}

// MARK: - CodableBadge

/// A badge (character + position) for JSON serialization.
struct CodableBadge: Codable {
    let character: String
    let position: String

    init(from badge: SpaceBadge) {
        character = badge.character
        position = badge.position.rawValue
    }

    func toSpaceBadge() -> SpaceBadge? {
        guard let pos = BadgePosition(rawValue: position) else {
            return nil
        }
        return SpaceBadge(character: character, position: pos)
    }
}

// MARK: - CodableColor

/// A color represented as RGBA components for JSON serialization.
struct CodableColor: Codable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(from color: NSColor) {
        let rgbColor = color.usingColorSpace(.sRGB) ?? color
        red = rgbColor.redComponent
        green = rgbColor.greenComponent
        blue = rgbColor.blueComponent
        alpha = rgbColor.alphaComponent
    }

    func toNSColor() -> NSColor {
        // Match the sRGB space used during serialization for an exact round-trip
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

// MARK: - CodableSpaceColors

/// Space colors (foreground/background/symbol) for JSON serialization.
struct CodableSpaceColors: Codable {
    let foreground: CodableColor
    let background: CodableColor
    /// Optional so backups written before these colors existed still decode
    let symbol: CodableColor?
    let symbolBackground: CodableColor?

    init(from colors: SpaceColors) {
        foreground = CodableColor(from: colors.foreground)
        background = CodableColor(from: colors.background)
        symbol = colors.symbol.map { CodableColor(from: $0) }
        symbolBackground = colors.symbolBackground.map { CodableColor(from: $0) }
    }

    func toSpaceColors() -> SpaceColors? {
        SpaceColors(
            foreground: foreground.toNSColor(),
            background: background.toNSColor(),
            symbol: symbol?.toNSColor(),
            symbolBackground: symbolBackground?.toNSColor()
        )
    }
}

// MARK: - CodableSpaceFont

/// A font stored by name and size for JSON serialization.
struct CodableSpaceFont: Codable {
    let name: String
    let size: Double

    init(from font: SpaceFont) {
        name = font.font.fontName
        size = font.font.pointSize
    }

    func toSpaceFont() -> SpaceFont? {
        // NSFont(name:size:) does not support private system font names
        // (".AppleSystemUIFont", ".SFNS..."): the lookup sometimes returns
        // a fallback at the default size rather than failing. A size
        // mismatch marks that case, and the system font at the recorded
        // size is what the backup meant.
        if let font = NSFont(name: name, size: size), font.pointSize == size {
            return SpaceFont(font: font)
        }
        guard name.hasPrefix(".") else {
            return nil
        }
        return SpaceFont(font: NSFont.systemFont(ofSize: size))
    }
}

// MARK: - BackupError

enum BackupError: LocalizedError {
    case encodingFailed
    case decodingFailed(Error)
    case fileReadFailed(URL, Error)
    case fileWriteFailed(URL, Error)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            Localization.errorBackupEncodingFailed
        case let .decodingFailed(error):
            String(format: Localization.errorBackupDecodingFailed, error.localizedDescription)
        case let .fileReadFailed(url, error):
            String(format: Localization.errorBackupFileReadFailed, url.lastPathComponent, error.localizedDescription)
        case let .fileWriteFailed(url, error):
            String(format: Localization.errorBackupFileWriteFailed, url.lastPathComponent, error.localizedDescription)
        case .invalidData:
            Localization.errorBackupInvalidData
        }
    }
}

// MARK: - UpdaterSettingsProvider

/// The General pane's two update preferences, which Sparkle keeps in its
/// own defaults. The live updater conforms; tests inject a stub.
@MainActor
protocol UpdaterSettingsProvider: AnyObject {
    var automaticallyChecksForUpdates: Bool { get set }
    var automaticallyDownloadsUpdates: Bool { get set }
}

/// Serializes file reads and JSON decoding off the main actor.
private actor BackupFileReader {
    static let shared = BackupFileReader()

    func read(_ url: URL) throws -> Backup {
        let data: Data
        do {
            data = try readData(from: url)
        } catch {
            throw BackupError.fileReadFailed(url, error)
        }
        return try BackupManager.decode(data)
    }

    private func readData(from url: URL) throws -> Data {
        // Open nonblocking so inspecting a pipe never waits for a writer.
        let descriptor = try url.withUnsafeFileSystemRepresentation { path in
            guard let path else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
            guard fd >= 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            return fd
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }

        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            throw POSIXError(.EFTYPE)
        }
        let limit = BackupManager.maximumImportBytes
        guard info.st_size <= limit else {
            throw CocoaError(.fileReadTooLarge)
        }

        // Enforce the limit on the open file even if it grows after fstat.
        var data = Data()
        while let chunk = try handle.read(upToCount: min(64 * 1024, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else {
                throw CocoaError(.fileReadTooLarge)
            }
        }
        return data
    }
}

// MARK: - BackupManager

/// Handles encoding and decoding of WhichSpace configuration.
@MainActor
enum BackupManager {
    nonisolated static let maximumImportBytes = 4 * 1024 * 1024

    /// Default filename for exported backup.
    static let defaultFilename = "WhichSpaceSettings.json"

    /// Encodes the current settings to a JSON string. Hotkeys are passed in
    /// rather than read here: the hotkey library stores bindings in the host
    /// app's standard defaults domain, which keeps this function pure for
    /// tests running inside the real app.
    static func encode(
        store: DefaultsStore = AppEnvironment.shared.store,
        launchAtLogin: LaunchAtLoginProvider = DefaultLaunchAtLoginProvider(),
        hotkeys: [String: String] = [:],
        updaterSettings: (any UpdaterSettingsProvider)? = nil
    ) throws -> String {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            throw BackupError.encodingFailed
        }

        let settings = BackupSettings(
            automaticallyChecksForUpdates: updaterSettings?.automaticallyChecksForUpdates,
            automaticallyDownloadsUpdates: updaterSettings?.automaticallyDownloadsUpdates,
            classicSpaceSwitching: store.classicSpaceSwitching,
            clickToSwitchSpaces: store.clickToSwitchSpacesChoice,
            confirmCloseSpace: store.confirmCloseSpace,
            inactiveSpaceOpacity: store.inactiveSpaceOpacity,
            displayOrder: store.displayOrder.rawValue,
            emojiPickerSkinTone: store.emojiPickerSkinTone.rawValue,
            fullscreenIconStyle: store.fullscreenIconStyle.rawValue,
            hideEmptySpaces: store.hideEmptySpaces,
            hideFullscreenApps: store.hideFullscreenApps,
            countFullscreenApps: store.countFullscreenApps,
            keepOneIconVisible: store.keepOneIconVisible,
            minimumSpacesPerDisplay: store.minimumSpacesPerDisplay,
            horizontalScrollEnabled: store.horizontalScrollEnabled,
            hotkeysMoveSkipEmptySpaces: store.hotkeysMoveSkipEmptySpaces,
            hotkeysSendSkipEmptySpaces: store.hotkeysSendSkipEmptySpaces,
            hotkeysSkipEmptySpaces: store.hotkeysSkipEmptySpaces,
            includeNightlyUpdates: store.includeNightlyUpdates,
            instantSwipes: store.instantSwipes,
            invertHorizontalScroll: store.invertHorizontalScroll,
            invertVerticalScroll: store.invertVerticalScroll,
            launchAtLogin: launchAtLogin.isEnabled,
            leftClickAction: store.leftClickAction.rawValue,
            localSpaceNumbers: store.localSpaceNumbers,
            middleClickAction: store.middleClickAction.rawValue,
            moveApplicationAlertSuppress: store.moveApplicationAlertSuppress,
            paddingScale: store.paddingScale,
            preserveSystemSpaceNumbers: store.preserveSystemSpaceNumbers,
            rightClickAction: store.rightClickAction.rawValue,
            screenOrderNumbering: store.screenOrderNumbering,
            scrollHapticFeedback: store.scrollHapticFeedback,
            scrollHapticIntensity: store.scrollHapticIntensity,
            scrollSensitivity: store.scrollSensitivity,
            scrollWrapAround: store.scrollWrapAround,
            separatorColor: store.separatorColor.map { CodableColor(from: $0) },
            separatorStyle: store.separatorStyle.rawValue,
            showAllDisplays: store.showAllDisplays,
            showAllSpaces: store.showAllSpaces,
            showLabelsInMissionControl: store.showLabelsInMissionControl,
            shrinkIconToFit: store.shrinkIconToFit,
            sizeScale: store.sizeScale,
            soundName: store.soundName,
            spacePickerEmptyIndicator: store.spacePickerEmptyIndicator.rawValue,
            spacePickerMaxAppIcons: store.spacePickerMaxAppIcons,
            spacePickerStyle: store.spacePickerStyle.rawValue,
            verticalScrollEnabled: store.verticalScrollEnabled
        )

        let spacePreferences = BackupSpacePreferences(
            badges: store.spaceBadges,
            colors: store.spaceColors,
            fonts: store.spaceFonts,
            iconStyles: store.spaceIconStyles,
            labels: store.spaceLabels,
            labelStyles: store.spaceLabelStyles,
            skinTones: store.spaceSkinTones,
            sounds: store.spaceSounds,
            symbolGaps: store.spaceSymbolGaps,
            symbolPositions: store.spaceSymbolPositions,
            symbols: store.spaceSymbols,
            symbolWraps: store.spaceSymbolWraps
        )

        var displaySpacePreferences = [String: BackupSpacePreferences]()
        var displayIds = Set<String>()
        displayIds.formUnion(store.displaySpaceBadges.keys)
        displayIds.formUnion(store.displaySpaceColors.keys)
        displayIds.formUnion(store.displaySpaceFonts.keys)
        displayIds.formUnion(store.displaySpaceIconStyles.keys)
        displayIds.formUnion(store.displaySpaceLabels.keys)
        displayIds.formUnion(store.displaySpaceLabelStyles.keys)
        displayIds.formUnion(store.displaySpaceSkinTones.keys)
        displayIds.formUnion(store.displaySpaceSounds.keys)
        displayIds.formUnion(store.displaySpaceSymbolGaps.keys)
        displayIds.formUnion(store.displaySpaceSymbolPositions.keys)
        displayIds.formUnion(store.displaySpaceSymbols.keys)
        displayIds.formUnion(store.displaySpaceSymbolWraps.keys)

        for displayId in displayIds {
            displaySpacePreferences[displayId] = BackupSpacePreferences(
                badges: store.displaySpaceBadges[displayId] ?? [:],
                colors: store.displaySpaceColors[displayId] ?? [:],
                fonts: store.displaySpaceFonts[displayId] ?? [:],
                iconStyles: store.displaySpaceIconStyles[displayId] ?? [:],
                labels: store.displaySpaceLabels[displayId] ?? [:],
                labelStyles: store.displaySpaceLabelStyles[displayId] ?? [:],
                skinTones: store.displaySpaceSkinTones[displayId] ?? [:],
                sounds: store.displaySpaceSounds[displayId] ?? [:],
                symbolGaps: store.displaySpaceSymbolGaps[displayId] ?? [:],
                symbolPositions: store.displaySpaceSymbolPositions[displayId] ?? [:],
                symbols: store.displaySpaceSymbols[displayId] ?? [:],
                symbolWraps: store.displaySpaceSymbolWraps[displayId] ?? [:]
            )
        }

        let backup = Backup(
            bundleId: Bundle.main.bundleIdentifier ?? "io.gechr.WhichSpace",
            version: version,
            settings: settings,
            spacePreferences: spacePreferences,
            displaySpacePreferences: displaySpacePreferences,
            hotkeys: hotkeys
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        do {
            let data = try encoder.encode(backup)
            guard let jsonString = String(data: data, encoding: .utf8) else {
                throw BackupError.encodingFailed
            }
            return jsonString
        } catch let error as BackupError {
            throw error
        } catch {
            throw BackupError.encodingFailed
        }
    }

    /// Decodes a JSON string to a Backup object.
    static func decode(jsonString: String) throws -> Backup {
        try decode(Data(jsonString.utf8))
    }

    nonisolated static func decode(_ data: Data) throws -> Backup {
        do {
            return try JSONDecoder().decode(Backup.self, from: data)
        } catch {
            throw BackupError.decodingFailed(error)
        }
    }

    /// Loads configuration from a file URL and applies it to the store.
    /// `applyHotkeys` receives the backup's recorded bindings (empty when it
    /// carried none) and stays nil in tests, which must not touch the live
    /// bindings in the app's standard defaults domain.
    static func load(
        from url: URL,
        store: DefaultsStore = AppEnvironment.shared.store,
        launchAtLogin: LaunchAtLoginProvider = DefaultLaunchAtLoginProvider(),
        applyHotkeys: (([String: String]) -> Void)? = nil,
        updaterSettings: (any UpdaterSettingsProvider)? = nil
    ) async throws {
        let config = try await BackupFileReader.shared.read(url)
        apply(
            config,
            to: store,
            launchAtLogin: launchAtLogin,
            applyHotkeys: applyHotkeys,
            updaterSettings: updaterSettings
        )
    }

    /// Applies a config to the defaults store.
    static func apply(
        _ backup: Backup,
        to store: DefaultsStore,
        launchAtLogin: LaunchAtLoginProvider = DefaultLaunchAtLoginProvider(),
        applyHotkeys: (([String: String]) -> Void)? = nil,
        updaterSettings: (any UpdaterSettingsProvider)? = nil
    ) {
        // Apply global settings
        if let updaterSettings {
            if let checks = backup.settings.automaticallyChecksForUpdates {
                updaterSettings.automaticallyChecksForUpdates = checks
            }
            if let downloads = backup.settings.automaticallyDownloadsUpdates {
                updaterSettings.automaticallyDownloadsUpdates = downloads
            }
        }
        store.classicSpaceSwitching = backup.settings.classicSpaceSwitching
        store.clickToSwitchSpacesChoice = backup.settings.clickToSwitchSpaces
        store.confirmCloseSpace = backup.settings.confirmCloseSpace
        store.inactiveSpaceOpacity = backup.settings.inactiveSpaceOpacity
        store.displayOrder = backup.settings.displayOrder
            .flatMap { DisplayOrder(rawValue: $0) } ?? .system
        // Unrecognized values (from a newer app version or hand edit) keep the default
        store.emojiPickerSkinTone = SkinTone(rawValue: backup.settings.emojiPickerSkinTone) ?? .default
        store.fullscreenIconStyle = backup.settings.fullscreenIconStyle
            .flatMap { FullscreenIconStyle(rawValue: $0) } ?? .appIcon
        store.hideEmptySpaces = backup.settings.hideEmptySpaces
        store.hideFullscreenApps = backup.settings.hideFullscreenApps
        store.countFullscreenApps = backup.settings.countFullscreenApps
        store.keepOneIconVisible = backup.settings.keepOneIconVisible
        store.minimumSpacesPerDisplay = backup.settings.minimumSpacesPerDisplay
        store.horizontalScrollEnabled = backup.settings.horizontalScrollEnabled
        store.hotkeysMoveSkipEmptySpaces = backup.settings.hotkeysMoveSkipEmptySpaces
        store.hotkeysSendSkipEmptySpaces = backup.settings.hotkeysSendSkipEmptySpaces
        store.hotkeysSkipEmptySpaces = backup.settings.hotkeysSkipEmptySpaces
        store.includeNightlyUpdates = backup.settings.includeNightlyUpdates
        store.instantSwipes = backup.settings.instantSwipes
        store.invertHorizontalScroll = backup.settings.invertHorizontalScroll
        store.invertVerticalScroll = backup.settings.invertVerticalScroll
        var launchAtLogin = launchAtLogin
        launchAtLogin.isEnabled = backup.settings.launchAtLogin
        store.localSpaceNumbers = backup.settings.localSpaceNumbers
        store.leftClickAction = backup.settings.leftClickAction
            .flatMap { ClickAction(rawValue: $0) } ?? .switchSpace
        store.middleClickAction = backup.settings.middleClickAction
            .flatMap { ClickAction(rawValue: $0) } ?? .missionControl
        store.rightClickAction = backup.settings.rightClickAction
            .flatMap { ClickAction(rawValue: $0) } ?? .showMenu
        store.moveApplicationAlertSuppress = backup.settings.moveApplicationAlertSuppress
        store.paddingScale = (backup.settings.paddingScale ?? Layout.defaultPaddingScale)
            .clamped(to: Layout.paddingScaleRange)
        store.preserveSystemSpaceNumbers = backup.settings.preserveSystemSpaceNumbers
        store.screenOrderNumbering = backup.settings.screenOrderNumbering
        store.scrollHapticFeedback = backup.settings.scrollHapticFeedback
        store.scrollHapticIntensity = backup.settings.scrollHapticIntensity
        store.scrollSensitivity = backup.settings.scrollSensitivity.clamped(to: Layout.scrollSensitivityRange)
        store.scrollWrapAround = backup.settings.scrollWrapAround
        store.separatorColor = backup.settings.separatorColor?.toNSColor()
        store.separatorStyle = backup.settings.separatorStyle
            .flatMap { SeparatorStyle(rawValue: $0) } ?? .line
        // Route through SettingsConstraints so a hand-edited backup can't enable both
        SettingsConstraints.setShowAllDisplays(backup.settings.showAllDisplays, store: store)
        SettingsConstraints.setShowAllSpaces(backup.settings.showAllSpaces, store: store)
        store.shrinkIconToFit = backup.settings.shrinkIconToFit
        store.sizeScale = backup.settings.sizeScale.clamped(to: Layout.sizeScaleRange)
        store.showLabelsInMissionControl = backup.settings.showLabelsInMissionControl
        store.soundName = backup.settings.soundName
        store.spacePickerEmptyIndicator = backup.settings.spacePickerEmptyIndicator
            .flatMap { SpacePickerEmptyIndicator(rawValue: $0) } ?? .text
        store.restoreSpacePicker(
            style: backup.settings.spacePickerStyle.flatMap { SpacePickerStyle(rawValue: $0) } ?? .icons,
            maxAppIcons: backup.settings.spacePickerMaxAppIcons
        )
        store.verticalScrollEnabled = backup.settings.verticalScrollEnabled

        // Apply shared space preferences
        store.spaceBadges = backup.spacePreferences.toBadges()
        store.spaceColors = backup.spacePreferences.toSpaceColors()
        store.spaceFonts = backup.spacePreferences.toSpaceFonts()
        store.spaceIconStyles = backup.spacePreferences.toIconStyles()
        store.spaceLabels = backup.spacePreferences.toLabels()
        store.spaceLabelStyles = backup.spacePreferences.toLabelStyles()
        store.spaceSkinTones = backup.spacePreferences.toSkinTones()
        store.spaceSounds = backup.spacePreferences.toSounds()
        store.spaceSymbolGaps = backup.spacePreferences.toSymbolGaps()
        store.spaceSymbolPositions = backup.spacePreferences.toSymbolPositions()
        store.spaceSymbols = backup.spacePreferences.toSymbols()
        store.spaceSymbolWraps = backup.spacePreferences.toSymbolWraps()

        // Apply per-display space preferences
        var displayBadges = [String: [Int: SpaceBadge]]()
        var displayColors = [String: [Int: SpaceColors]]()
        var displayFonts = [String: [Int: SpaceFont]]()
        var displayStyles = [String: [Int: IconStyle]]()
        var displayLabels = [String: [Int: String]]()
        var displayLabelStyles = [String: [Int: IconStyle]]()
        var displayTones = [String: [Int: SkinTone]]()
        var displaySounds = [String: [Int: String]]()
        var displaySymbolGaps = [String: [Int: Double]]()
        var displaySymbolPositions = [String: [Int: SymbolPosition]]()
        var displaySymbols = [String: [Int: String]]()
        var displaySymbolWraps = [String: [Int: SymbolWrap]]()

        for (displayId, prefs) in backup.displaySpacePreferences {
            displayBadges[displayId] = prefs.toBadges()
            displayColors[displayId] = prefs.toSpaceColors()
            displayFonts[displayId] = prefs.toSpaceFonts()
            displayStyles[displayId] = prefs.toIconStyles()
            displayLabels[displayId] = prefs.toLabels()
            displayLabelStyles[displayId] = prefs.toLabelStyles()
            displayTones[displayId] = prefs.toSkinTones()
            displaySounds[displayId] = prefs.toSounds()
            displaySymbolGaps[displayId] = prefs.toSymbolGaps()
            displaySymbolPositions[displayId] = prefs.toSymbolPositions()
            displaySymbols[displayId] = prefs.toSymbols()
            displaySymbolWraps[displayId] = prefs.toSymbolWraps()
        }

        store.displaySpaceBadges = displayBadges
        store.displaySpaceColors = displayColors
        store.displaySpaceFonts = displayFonts
        store.displaySpaceIconStyles = displayStyles
        store.displaySpaceLabels = displayLabels
        store.displaySpaceLabelStyles = displayLabelStyles
        store.displaySpaceSkinTones = displayTones
        store.displaySpaceSounds = displaySounds
        store.displaySpaceSymbolGaps = displaySymbolGaps
        store.displaySpaceSymbolPositions = displaySymbolPositions
        store.displaySpaceSymbols = displaySymbols
        store.displaySpaceSymbolWraps = displaySymbolWraps

        // Legacy backups carried the per-display toggle; whichever family
        // it hid was dead data at export time, so purging it makes the
        // restore render exactly as the backup's install did.
        if let legacyPerDisplay = backup.settings.uniqueIconsPerDisplay {
            SpacePreferences.purgeHiddenScopeData(perDisplayWasEnabled: legacyPerDisplay, store: store)
        }

        applyHotkeys?(backup.hotkeys)

        NotificationCenter.default.post(name: .backupImported, object: nil)
    }

    /// Exports the current configuration to a file URL.
    static func export(
        to url: URL,
        store: DefaultsStore = AppEnvironment.shared.store,
        launchAtLogin: LaunchAtLoginProvider = DefaultLaunchAtLoginProvider(),
        hotkeys: [String: String] = [:],
        updaterSettings: (any UpdaterSettingsProvider)? = nil,
        confirmOverwrite: (() -> Bool)? = nil
    ) throws {
        let jsonString = try encode(
            store: store,
            launchAtLogin: launchAtLogin,
            hotkeys: hotkeys,
            updaterSettings: updaterSettings
        )
        let data = Data(jsonString.utf8)
        do {
            if let confirmOverwrite {
                do {
                    try data.write(to: url, options: .withoutOverwriting)
                    return
                } catch CocoaError.fileWriteFileExists {
                    guard confirmOverwrite() else {
                        return
                    }
                }
            }
            try data.write(to: url, options: .atomic)
        } catch {
            throw BackupError.fileWriteFailed(url, error)
        }
    }
}

// MARK: - Notification Extension

extension Notification.Name {
    static let backupImported = Notification.Name("backupImported")
}
