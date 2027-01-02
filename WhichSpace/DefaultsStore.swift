import AppKit
import Defaults

struct TypedKeySpec<Value: Defaults.Serializable>: @unchecked Sendable {
    let name: String
    let defaultValue: Value

    func key(suite: UserDefaults) -> Defaults.Key<Value> {
        Defaults.Key<Value>(name, default: defaultValue, suite: suite)
    }
}

/// Type-erased view of a `TypedKeySpec`, for heterogeneous registries.
protocol AnyKeySpec: Sendable {
    var name: String { get }
    func anyKey(suite: UserDefaults) -> Defaults._AnyKey
}

extension TypedKeySpec: AnyKeySpec {
    func anyKey(suite: UserDefaults) -> Defaults._AnyKey {
        key(suite: suite)
    }
}

// MARK: - KeySpecs

/// Central definitions of all app Defaults keys.
///
/// Keys are defined as specifications (name + default) rather than bound instances.
/// This enables `DefaultsStore` to create suite-specific keys for testing.
///
/// ## Adding New Keys
/// 1. Add the spec here following the existing pattern
/// 2. Add the corresponding property in `DefaultsStore`
/// 3. Tests will automatically pick up the new key
enum KeySpecs {
    /// The build version of the newest update a check has found, or empty
    /// when none is pending. Kept across launches so a dismissed update stays
    /// visible until it is installed or skipped.
    static let availableUpdateVersion = TypedKeySpec(name: "availableUpdateVersion", defaultValue: "")
    static let classicSpaceSwitching = TypedKeySpec(name: "classicSpaceSwitching", defaultValue: false)
    /// Unset until the user chooses in Settings or answers the first left
    /// click's prompt, so a click can tell a choice of off apart from no
    /// choice at all
    // swiftlint:disable:next discouraged_optional_boolean
    static let clickToSwitchSpaces = TypedKeySpec<Bool?>(name: "clickToSwitchSpaces", defaultValue: nil)
    static let confirmCloseSpace = TypedKeySpec(name: "confirmCloseSpace", defaultValue: true)
    static let inactiveSpaceOpacity = TypedKeySpec(
        name: "inactiveSpaceOpacity",
        defaultValue: Layout.defaultInactiveSpaceOpacity
    )
    static let displayOrder = TypedKeySpec(name: "displayOrder", defaultValue: DisplayOrder.system)
    static let displaySpaceBadges = TypedKeySpec(
        name: "displaySpaceBadges",
        defaultValue: [String: [Int: SpaceBadge]]()
    )
    static let displaySpaceColors = TypedKeySpec(
        name: "displaySpaceColors",
        defaultValue: [String: [Int: SpaceColors]]()
    )
    static let displaySpaceFonts = TypedKeySpec(
        name: "displaySpaceFonts",
        defaultValue: [String: [Int: SpaceFont]]()
    )
    static let displaySpaceIconStyles = TypedKeySpec(
        name: "displaySpaceIconStyles",
        defaultValue: [String: [Int: IconStyle]]()
    )
    static let displaySpaceLabels = TypedKeySpec(
        name: "displaySpaceLabels",
        defaultValue: [String: [Int: String]]()
    )
    static let displaySpaceLabelStyles = TypedKeySpec(
        name: "displaySpaceLabelStyles",
        defaultValue: [String: [Int: IconStyle]]()
    )
    static let displaySpaceSkinTones = TypedKeySpec(
        name: "displaySpaceSkinTones",
        defaultValue: [String: [Int: SkinTone]]()
    )
    static let displaySpaceSounds = TypedKeySpec(
        name: "displaySpaceSounds",
        defaultValue: [String: [Int: String]]()
    )
    static let displaySpaceSymbolGaps = TypedKeySpec(
        name: "displaySpaceSymbolGaps",
        defaultValue: [String: [Int: Double]]()
    )
    static let displaySpaceSymbolPositions = TypedKeySpec(
        name: "displaySpaceSymbolPositions",
        defaultValue: [String: [Int: SymbolPosition]]()
    )
    static let displaySpaceSymbols = TypedKeySpec(
        name: "displaySpaceSymbols",
        defaultValue: [String: [Int: String]]()
    )
    static let displaySpaceSymbolWraps = TypedKeySpec(
        name: "displaySpaceSymbolWraps",
        defaultValue: [String: [Int: SymbolWrap]]()
    )
    static let emojiPickerSkinTone = TypedKeySpec(name: "emojiPickerSkinTone", defaultValue: SkinTone.default)
    static let fullscreenIconStyle = TypedKeySpec(
        name: "fullscreenIconStyle",
        defaultValue: FullscreenIconStyle.appIcon
    )
    static let hiddenSpaces = TypedKeySpec(name: "hiddenSpaces", defaultValue: Set<String>())
    static let horizontalScrollEnabled = TypedKeySpec(name: "horizontalScrollEnabled", defaultValue: false)
    static let hotkeysMoveSkipEmptySpaces = TypedKeySpec(name: "hotkeysMoveSkipEmptySpaces", defaultValue: false)
    static let hotkeysSendSkipEmptySpaces = TypedKeySpec(name: "hotkeysSendSkipEmptySpaces", defaultValue: false)
    static let hotkeysSkipEmptySpaces = TypedKeySpec(name: "hotkeysSkipEmptySpaces", defaultValue: false)
    static let includeNightlyUpdates = TypedKeySpec(name: "includeNightlyUpdates", defaultValue: false)
    static let invertHorizontalScroll = TypedKeySpec(name: "invertHorizontalScroll", defaultValue: false)
    static let invertVerticalScroll = TypedKeySpec(name: "invertVerticalScroll", defaultValue: false)
    static let paddingScale = TypedKeySpec(name: "paddingScale", defaultValue: Layout.defaultPaddingScale)
    static let preserveSystemSpaceNumbers = TypedKeySpec(name: "preserveSystemSpaceNumbers", defaultValue: false)
    static let screenOrderNumbering = TypedKeySpec(name: "screenOrderNumbering", defaultValue: false)
    static let hideEmptySpaces = TypedKeySpec(name: "hideEmptySpaces", defaultValue: false)
    static let hideFullscreenApps = TypedKeySpec(name: "hideFullscreenApps", defaultValue: false)
    static let countFullscreenApps = TypedKeySpec(name: "countFullscreenApps", defaultValue: false)
    static let keepOneIconVisible = TypedKeySpec(name: "keepOneIconVisible", defaultValue: true)
    static let minimumSpacesPerDisplay = TypedKeySpec(name: "minimumSpacesPerDisplay", defaultValue: 1)
    static let leftClickAction = TypedKeySpec(name: "leftClickAction", defaultValue: ClickAction.switchSpace)
    static let instantSwipes = TypedKeySpec(name: "instantSwipes", defaultValue: true)
    static let localSpaceNumbers = TypedKeySpec(name: "localSpaceNumbers", defaultValue: false)
    static let middleClickAction = TypedKeySpec(name: "middleClickAction", defaultValue: ClickAction.missionControl)
    static let rightClickAction = TypedKeySpec(name: "rightClickAction", defaultValue: ClickAction.showMenu)
    static let moveApplicationAlertSuppress = TypedKeySpec(
        // Legacy stored name kept for compatibility
        name: "moveToApplicationsFolderAlertSuppress",
        defaultValue: false
    )
    static let scrollHapticFeedback = TypedKeySpec(
        name: "scrollHapticFeedback",
        defaultValue: false
    )
    static let scrollHapticIntensity = TypedKeySpec(
        name: "scrollHapticIntensity",
        defaultValue: Layout.defaultScrollHapticIntensity
    )
    static let scrollSensitivity = TypedKeySpec(
        name: "scrollSensitivity",
        defaultValue: Layout.defaultScrollSensitivity
    )
    static let scrollWrapAround = TypedKeySpec(name: "scrollWrapAround", defaultValue: false)
    static let verticalScrollEnabled = TypedKeySpec(name: "verticalScrollEnabled", defaultValue: false)
    static let separatorColor = TypedKeySpec(name: "separatorColor", defaultValue: Data?.none)
    static let separatorStyle = TypedKeySpec(name: "separatorStyle", defaultValue: SeparatorStyle.line)
    static let showAllDisplays = TypedKeySpec(name: "showAllDisplays", defaultValue: false)
    static let showAllSpaces = TypedKeySpec(name: "showAllSpaces", defaultValue: false)
    static let showLabelsInMissionControl = TypedKeySpec(name: "showLabelsInMissionControl", defaultValue: true)
    static let shrinkIconToFit = TypedKeySpec(name: "shrinkIconToFit", defaultValue: false)
    static let sizeScale = TypedKeySpec(name: "sizeScale", defaultValue: Layout.defaultSizeScale)
    static let soundName = TypedKeySpec(name: "soundName", defaultValue: "")
    static let spaceBadges = TypedKeySpec(name: "spaceBadges", defaultValue: [Int: SpaceBadge]())
    static let spaceColors = TypedKeySpec(name: "spaceColors", defaultValue: [Int: SpaceColors]())
    static let spaceFonts = TypedKeySpec(name: "spaceFonts", defaultValue: [Int: SpaceFont]())
    static let spaceIconStyles = TypedKeySpec(name: "spaceIconStyles", defaultValue: [Int: IconStyle]())
    static let spaceLabels = TypedKeySpec(name: "spaceLabels", defaultValue: [Int: String]())
    static let spaceLabelStyles = TypedKeySpec(name: "spaceLabelStyles", defaultValue: [Int: IconStyle]())
    static let spaceOrders = TypedKeySpec(name: "spaceOrders", defaultValue: [String: [String]]())
    static let spacePickerEmptyIndicator = TypedKeySpec(
        name: "spacePickerEmptyIndicator",
        defaultValue: SpacePickerEmptyIndicator.text
    )
    static let spacePickerMaxAppIcons = TypedKeySpec(
        name: "spacePickerMaxAppIcons",
        defaultValue: Layout.defaultSpacePickerMaxAppIcons
    )
    static let spacePickerStyle = TypedKeySpec(name: "spacePickerStyle", defaultValue: SpacePickerStyle.icons)
    static let spaceSkinTones = TypedKeySpec(name: "spaceSkinTones", defaultValue: [Int: SkinTone]())
    static let spaceSounds = TypedKeySpec(name: "spaceSounds", defaultValue: [Int: String]())
    static let spaceStyleMigrationVersion = TypedKeySpec(name: "spaceStyleMigrationVersion", defaultValue: 0)
    static let spaceSymbolGaps = TypedKeySpec(name: "spaceSymbolGaps", defaultValue: [Int: Double]())
    static let spaceSymbolPositions = TypedKeySpec(
        name: "spaceSymbolPositions",
        defaultValue: [Int: SymbolPosition]()
    )
    static let spaceSymbols = TypedKeySpec(name: "spaceSymbols", defaultValue: [Int: String]())
    static let spaceSymbolWraps = TypedKeySpec(name: "spaceSymbolWraps", defaultValue: [Int: SymbolWrap]())

    /// The single key registry: reset, test enumeration, and icon-change
    /// observation all derive from it, so a new key only needs an entry
    /// here and a `DefaultsStore` accessor.
    static let allSpecs: [any AnyKeySpec] = [
        availableUpdateVersion,
        classicSpaceSwitching,
        clickToSwitchSpaces,
        confirmCloseSpace,
        inactiveSpaceOpacity,
        displayOrder,
        displaySpaceBadges,
        displaySpaceColors,
        displaySpaceFonts,
        displaySpaceIconStyles,
        displaySpaceLabels,
        displaySpaceLabelStyles,
        displaySpaceSkinTones,
        displaySpaceSounds,
        displaySpaceSymbolGaps,
        displaySpaceSymbolPositions,
        displaySpaceSymbols,
        displaySpaceSymbolWraps,
        emojiPickerSkinTone,
        fullscreenIconStyle,
        hiddenSpaces,
        hideEmptySpaces,
        hideFullscreenApps,
        countFullscreenApps,
        keepOneIconVisible,
        minimumSpacesPerDisplay,
        horizontalScrollEnabled,
        hotkeysMoveSkipEmptySpaces,
        hotkeysSendSkipEmptySpaces,
        hotkeysSkipEmptySpaces,
        includeNightlyUpdates,
        instantSwipes,
        invertHorizontalScroll,
        invertVerticalScroll,
        leftClickAction,
        localSpaceNumbers,
        middleClickAction,
        moveApplicationAlertSuppress,
        paddingScale,
        preserveSystemSpaceNumbers,
        rightClickAction,
        screenOrderNumbering,
        scrollHapticFeedback,
        scrollHapticIntensity,
        scrollSensitivity,
        scrollWrapAround,
        separatorColor,
        separatorStyle,
        showAllDisplays,
        showAllSpaces,
        showLabelsInMissionControl,
        shrinkIconToFit,
        sizeScale,
        soundName,
        spaceBadges,
        spaceColors,
        spaceFonts,
        spaceIconStyles,
        spaceLabels,
        spaceLabelStyles,
        spaceOrders,
        spacePickerEmptyIndicator,
        spacePickerMaxAppIcons,
        spacePickerStyle,
        spaceSkinTones,
        spaceSounds,
        spaceStyleMigrationVersion,
        spaceSymbolGaps,
        spaceSymbolPositions,
        spaceSymbols,
        spaceSymbolWraps,
        verticalScrollEnabled,
    ]

    /// Keys that never affect status bar icon rendering. Everything else is
    /// observed for external defaults writes, so a newly added key is
    /// icon-affecting by default - the safe direction for cache invalidation.
    static let nonIconKeyNames: Set<String> = [
        availableUpdateVersion.name,
        classicSpaceSwitching.name,
        clickToSwitchSpaces.name,
        confirmCloseSpace.name,
        displaySpaceSounds.name,
        horizontalScrollEnabled.name,
        hotkeysMoveSkipEmptySpaces.name,
        hotkeysSendSkipEmptySpaces.name,
        hotkeysSkipEmptySpaces.name,
        includeNightlyUpdates.name,
        instantSwipes.name,
        invertHorizontalScroll.name,
        invertVerticalScroll.name,
        leftClickAction.name,
        middleClickAction.name,
        moveApplicationAlertSuppress.name,
        rightClickAction.name,
        scrollHapticFeedback.name,
        scrollHapticIntensity.name,
        scrollSensitivity.name,
        scrollWrapAround.name,
        showLabelsInMissionControl.name,
        soundName.name,
        spaceOrders.name,
        spacePickerEmptyIndicator.name,
        spacePickerMaxAppIcons.name,
        spacePickerStyle.name,
        spaceSounds.name,
        spaceStyleMigrationVersion.name,
        verticalScrollEnabled.name,
    ]

    /// Icon-affecting keys that change how the status item looks but never how
    /// wide it draws. Growing a shrunk item back reflows every icon to its
    /// left, so these are the edits not worth spending a reflow on; everything
    /// else is treated as width-affecting, which is the safe direction - an
    /// unnecessary reflow costs a repaint, a missed one leaves the shrink
    /// ladder stuck at a level the new width no longer needs.
    ///
    /// Colors and skin tones repaint the same glyph, and a display separator
    /// occupies `Layout.displaySeparatorWidth` whichever style draws it.
    static let widthNeutralKeyNames: Set<String> = [
        displaySpaceColors.name,
        displaySpaceSkinTones.name,
        emojiPickerSkinTone.name,
        inactiveSpaceOpacity.name,
        separatorColor.name,
        separatorStyle.name,
        spaceColors.name,
        spaceSkinTones.name,
    ]

    /// All key names for enumeration (e.g. in tests).
    static var allKeyNames: Set<String> {
        Set(allSpecs.map(\.name))
    }
}

// MARK: - DefaultsStore

/// Provides access to app preferences backed by a specific UserDefaults suite.
///
/// ## Production Usage
/// Use `AppEnvironment.shared.store` which uses `UserDefaults.standard`:
/// ```swift
/// let store = AppEnvironment.shared.store
/// store.showAllSpaces = true
/// ```
///
/// ## Test Usage
/// Create an isolated store with a per-test suite:
/// ```swift
/// let suite = UserDefaults(suiteName: UUID().uuidString)!
/// let store = DefaultsStore(suite: suite)
/// // Each test gets its own isolated store
/// ```
///
/// ## Parallel Test Safety
/// With per-test suites, tests can safely run in parallel without interference.
@MainActor
final class DefaultsStore {
    let suite: UserDefaults

    /// Incremented on every write and invalidation; a cheap change token for caches keyed on preferences
    private(set) var mutationCount = 0

    /// Memoized decoded values, keyed by spec name. The `Defaults` library
    /// does NOT cache reads - every get re-deserializes the entire stored
    /// value (an `NSKeyedUnarchiver` round-trip per entry for colors and
    /// fonts), which makes per-space reads O(n) and a full render pass
    /// O(n^2) in customized spaces. Populated on first read, refreshed on
    /// write, dropped via `invalidateCachedValues()` for external changes.
    private var cachedValues: [String: Any] = [:]
    private var cachedSeparatorColor: NSColor??

    init(suite: UserDefaults, domainName: String? = Bundle.main.bundleIdentifier) {
        self.suite = suite
        migrateLegacyPreferences(in: domainName)
        migrateSpacePickerWithoutAppIcons(in: domainName)
    }

    private func migrateSpacePickerWithoutAppIcons(in domainName: String?) {
        let name = KeySpecs.spacePickerMaxAppIcons.name
        guard let domainName, let saved = suite.persistentDomain(forName: domainName),
              (saved[name] as? NSNumber)?.intValue == 0
        else { return }

        restoreSpacePicker(style: spacePickerStyle, maxAppIcons: 0)
    }

    /// Applies a saved style and cap, reading a cap of 0 as a style without
    /// app icons.
    func restoreSpacePicker(style: SpacePickerStyle, maxAppIcons: Int) {
        let iconsOff = maxAppIcons == 0
        spacePickerStyle = iconsOff && style.showsAppIcons ? .name : style
        spacePickerMaxAppIcons = iconsOff ? Layout.defaultSpacePickerMaxAppIcons : maxAppIcons
    }

    private func migrateLegacyPreferences(in domainName: String?) {
        guard suite.object(forKey: "dimInactiveSpaces") != nil || suite.object(forKey: "hideSingleSpace") != nil,
              let domainName, let saved = suite.persistentDomain(forName: domainName)
        else { return }

        // Only explicitly saved values take precedence over the old toggles.
        if let dim = saved["dimInactiveSpaces"] as? NSNumber {
            if !dim.boolValue, saved[KeySpecs.inactiveSpaceOpacity.name] == nil {
                inactiveSpaceOpacity = 100
            }
            suite.removeObject(forKey: "dimInactiveSpaces")
        }
        if let hide = saved["hideSingleSpace"] as? NSNumber {
            if saved[KeySpecs.minimumSpacesPerDisplay.name] == nil {
                minimumSpacesPerDisplay = hide.boolValue ? 2 : 1
            }
            if saved[KeySpecs.keepOneIconVisible.name] == nil {
                keepOneIconVisible = !hide.boolValue
            }
            suite.removeObject(forKey: "hideSingleSpace")
        }
    }

    /// Read/write a defaults value via its `TypedKeySpec`, memoizing decoded
    /// values so repeated reads don't re-deserialize the whole value.
    private subscript<V>(spec: TypedKeySpec<V>) -> V {
        get {
            // Presence decides the hit: casting an absent entry to an
            // optional V succeeds as nil, which would shadow the stored
            // value with a phantom nil. Values are boxed via `as Any` on
            // insert so a nil optional stays in the dictionary instead of
            // removing its key.
            if let index = cachedValues.index(forKey: spec.name),
               let cached = cachedValues[index].value as? V
            {
                return cached
            }
            let value = Defaults[spec.key(suite: suite)]
            cachedValues[spec.name] = value as Any
            return value
        }
        set {
            Defaults[spec.key(suite: suite)] = newValue
            cachedValues[spec.name] = newValue as Any
            mutationCount += 1
        }
    }

    /// Drops memoized decoded values. Call when the underlying suite changes
    /// outside this store (e.g. an external `defaults write`).
    func invalidateCachedValues() {
        cachedValues.removeAll()
        cachedSeparatorColor = nil
        mutationCount += 1
    }

    /// Returns a suite-bound `Defaults.Key` for the given spec. Used by callers
    /// that need a typed key for observation (e.g. `Defaults.updates(_:)`)
    /// rather than a value.
    func keyFor<V>(_ spec: TypedKeySpec<V>) -> Defaults.Key<V> {
        spec.key(suite: suite)
    }

    /// All suite-bound keys, derived from the `KeySpecs` registry.
    var allKeys: [Defaults._AnyKey] {
        KeySpecs.allSpecs.map { $0.anyKey(suite: suite) }
    }

    /// Suite-bound keys for every preference that can change how wide the
    /// status item draws, and so earns the shrink ladder another attempt at
    /// full size.
    var widthAffectingKeys: [Defaults._AnyKey] {
        KeySpecs.allSpecs
            .filter {
                !KeySpecs.nonIconKeyNames.contains($0.name)
                    && !KeySpecs.widthNeutralKeyNames.contains($0.name)
            }
            .map { $0.anyKey(suite: suite) }
    }

    /// Suite-bound keys for every preference that repaints the icon at the
    /// same width.
    var widthNeutralIconKeys: [Defaults._AnyKey] {
        KeySpecs.allSpecs
            .filter { KeySpecs.widthNeutralKeyNames.contains($0.name) }
            .map { $0.anyKey(suite: suite) }
    }

    /// Suite-bound keys for every preference that never affects icon
    /// rendering. These still need observing: external defaults writes must
    /// drop the memo cache or reads keep returning the stale cached value.
    var nonIconKeys: [Defaults._AnyKey] {
        KeySpecs.allSpecs
            .filter { KeySpecs.nonIconKeyNames.contains($0.name) }
            .map { $0.anyKey(suite: suite) }
    }

    // MARK: - Property Accessors

    var availableUpdateVersion: String {
        get { self[KeySpecs.availableUpdateVersion] }
        set { self[KeySpecs.availableUpdateVersion] = newValue }
    }

    var classicSpaceSwitching: Bool {
        get { self[KeySpecs.classicSpaceSwitching] }
        set { self[KeySpecs.classicSpaceSwitching] = newValue }
    }

    var clickToSwitchSpaces: Bool {
        get { clickToSwitchSpacesChoice ?? false }
        set { clickToSwitchSpacesChoice = newValue }
    }

    /// The stored click-to-switch choice, `nil` when nothing has set it yet.
    // swiftlint:disable:next discouraged_optional_boolean
    var clickToSwitchSpacesChoice: Bool? {
        get { self[KeySpecs.clickToSwitchSpaces] }
        set { self[KeySpecs.clickToSwitchSpaces] = newValue }
    }

    var confirmCloseSpace: Bool {
        get { self[KeySpecs.confirmCloseSpace] }
        set { self[KeySpecs.confirmCloseSpace] = newValue }
    }

    var inactiveSpaceOpacity: Double {
        get { self[KeySpecs.inactiveSpaceOpacity] }
        set { self[KeySpecs.inactiveSpaceOpacity] = newValue.clamped(to: Layout.inactiveSpaceOpacityRange) }
    }

    var displayOrder: DisplayOrder {
        get { self[KeySpecs.displayOrder] }
        set { self[KeySpecs.displayOrder] = newValue }
    }

    var displaySpaceBadges: [String: [Int: SpaceBadge]] {
        get { self[KeySpecs.displaySpaceBadges] }
        set { self[KeySpecs.displaySpaceBadges] = newValue }
    }

    var displaySpaceColors: [String: [Int: SpaceColors]] {
        get { self[KeySpecs.displaySpaceColors] }
        set { self[KeySpecs.displaySpaceColors] = newValue }
    }

    var displaySpaceFonts: [String: [Int: SpaceFont]] {
        get { self[KeySpecs.displaySpaceFonts] }
        set { self[KeySpecs.displaySpaceFonts] = newValue }
    }

    var displaySpaceIconStyles: [String: [Int: IconStyle]] {
        get { self[KeySpecs.displaySpaceIconStyles] }
        set { self[KeySpecs.displaySpaceIconStyles] = newValue }
    }

    var displaySpaceLabels: [String: [Int: String]] {
        get { self[KeySpecs.displaySpaceLabels] }
        set { self[KeySpecs.displaySpaceLabels] = newValue }
    }

    var displaySpaceLabelStyles: [String: [Int: IconStyle]] {
        get { self[KeySpecs.displaySpaceLabelStyles] }
        set { self[KeySpecs.displaySpaceLabelStyles] = newValue }
    }

    var displaySpaceSkinTones: [String: [Int: SkinTone]] {
        get { self[KeySpecs.displaySpaceSkinTones] }
        set { self[KeySpecs.displaySpaceSkinTones] = newValue }
    }

    var displaySpaceSounds: [String: [Int: String]] {
        get { self[KeySpecs.displaySpaceSounds] }
        set { self[KeySpecs.displaySpaceSounds] = newValue }
    }

    var displaySpaceSymbolGaps: [String: [Int: Double]] {
        get { self[KeySpecs.displaySpaceSymbolGaps] }
        set { self[KeySpecs.displaySpaceSymbolGaps] = newValue }
    }

    var displaySpaceSymbolPositions: [String: [Int: SymbolPosition]] {
        get { self[KeySpecs.displaySpaceSymbolPositions] }
        set { self[KeySpecs.displaySpaceSymbolPositions] = newValue }
    }

    var displaySpaceSymbols: [String: [Int: String]] {
        get { self[KeySpecs.displaySpaceSymbols] }
        set { self[KeySpecs.displaySpaceSymbols] = newValue }
    }

    var displaySpaceSymbolWraps: [String: [Int: SymbolWrap]] {
        get { self[KeySpecs.displaySpaceSymbolWraps] }
        set { self[KeySpecs.displaySpaceSymbolWraps] = newValue }
    }

    var emojiPickerSkinTone: SkinTone {
        get { self[KeySpecs.emojiPickerSkinTone] }
        set { self[KeySpecs.emojiPickerSkinTone] = newValue }
    }

    var fullscreenIconStyle: FullscreenIconStyle {
        get { self[KeySpecs.fullscreenIconStyle] }
        set { self[KeySpecs.fullscreenIconStyle] = newValue }
    }

    /// The Spaces hidden from the menu bar, by `SpaceEntry.orderIdentity`, so
    /// each stays hidden wherever it moves. Device-local state, not part of
    /// settings backups.
    var hiddenSpaces: Set<String> {
        get { self[KeySpecs.hiddenSpaces] }
        set { self[KeySpecs.hiddenSpaces] = newValue }
    }

    var hideEmptySpaces: Bool {
        get { self[KeySpecs.hideEmptySpaces] }
        set { self[KeySpecs.hideEmptySpaces] = newValue }
    }

    var hideFullscreenApps: Bool {
        get { self[KeySpecs.hideFullscreenApps] }
        set { self[KeySpecs.hideFullscreenApps] = newValue }
    }

    var countFullscreenApps: Bool {
        get { self[KeySpecs.countFullscreenApps] }
        set { self[KeySpecs.countFullscreenApps] = newValue }
    }

    var keepOneIconVisible: Bool {
        get { self[KeySpecs.keepOneIconVisible] }
        set { self[KeySpecs.keepOneIconVisible] = newValue }
    }

    var minimumSpacesPerDisplay: Int {
        get { self[KeySpecs.minimumSpacesPerDisplay].clamped(to: Layout.minimumSpacesPerDisplayRange) }
        set { self[KeySpecs.minimumSpacesPerDisplay] = newValue.clamped(to: Layout.minimumSpacesPerDisplayRange) }
    }

    var horizontalScrollEnabled: Bool {
        get { self[KeySpecs.horizontalScrollEnabled] }
        set { self[KeySpecs.horizontalScrollEnabled] = newValue }
    }

    var hotkeysMoveSkipEmptySpaces: Bool {
        get { self[KeySpecs.hotkeysMoveSkipEmptySpaces] }
        set { self[KeySpecs.hotkeysMoveSkipEmptySpaces] = newValue }
    }

    var hotkeysSendSkipEmptySpaces: Bool {
        get { self[KeySpecs.hotkeysSendSkipEmptySpaces] }
        set { self[KeySpecs.hotkeysSendSkipEmptySpaces] = newValue }
    }

    var hotkeysSkipEmptySpaces: Bool {
        get { self[KeySpecs.hotkeysSkipEmptySpaces] }
        set { self[KeySpecs.hotkeysSkipEmptySpaces] = newValue }
    }

    var includeNightlyUpdates: Bool {
        get { self[KeySpecs.includeNightlyUpdates] }
        set { self[KeySpecs.includeNightlyUpdates] = newValue }
    }

    var invertHorizontalScroll: Bool {
        get { self[KeySpecs.invertHorizontalScroll] }
        set { self[KeySpecs.invertHorizontalScroll] = newValue }
    }

    var invertVerticalScroll: Bool {
        get { self[KeySpecs.invertVerticalScroll] }
        set { self[KeySpecs.invertVerticalScroll] = newValue }
    }

    var localSpaceNumbers: Bool {
        get { self[KeySpecs.localSpaceNumbers] }
        set { self[KeySpecs.localSpaceNumbers] = newValue }
    }

    var moveApplicationAlertSuppress: Bool {
        get { self[KeySpecs.moveApplicationAlertSuppress] }
        set { self[KeySpecs.moveApplicationAlertSuppress] = newValue }
    }

    var paddingScale: Double {
        get { self[KeySpecs.paddingScale] }
        set { self[KeySpecs.paddingScale] = newValue }
    }

    var preserveSystemSpaceNumbers: Bool {
        get { self[KeySpecs.preserveSystemSpaceNumbers] }
        set { self[KeySpecs.preserveSystemSpaceNumbers] = newValue }
    }

    var screenOrderNumbering: Bool {
        get { self[KeySpecs.screenOrderNumbering] }
        set { self[KeySpecs.screenOrderNumbering] = newValue }
    }

    /// The numbering picker's view of `localSpaceNumbers` and
    /// `screenOrderNumbering`. Restarted numbering wins when both are set.
    var spaceNumbering: SpaceNumbering {
        get {
            if localSpaceNumbers {
                return .perDisplay
            }
            return screenOrderNumbering ? .acrossDisplaysScreenOrder : .acrossDisplays
        }
        set {
            localSpaceNumbers = newValue == .perDisplay
            screenOrderNumbering = newValue == .acrossDisplaysScreenOrder
        }
    }

    var scrollHapticFeedback: Bool {
        get { self[KeySpecs.scrollHapticFeedback] }
        set { self[KeySpecs.scrollHapticFeedback] = newValue }
    }

    var scrollHapticIntensity: Int {
        get { self[KeySpecs.scrollHapticIntensity] }
        set { self[KeySpecs.scrollHapticIntensity] = newValue.clamped(to: Layout.scrollHapticIntensityRange) }
    }

    var scrollSensitivity: Double {
        get { self[KeySpecs.scrollSensitivity] }
        set { self[KeySpecs.scrollSensitivity] = newValue }
    }

    var scrollWrapAround: Bool {
        get { self[KeySpecs.scrollWrapAround] }
        set { self[KeySpecs.scrollWrapAround] = newValue }
    }

    var separatorColor: NSColor? {
        get {
            if let cached = cachedSeparatorColor {
                return cached
            }
            guard let data = self[KeySpecs.separatorColor]
            else {
                cachedSeparatorColor = .some(nil)
                return nil
            }
            do {
                let color = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data)
                cachedSeparatorColor = .some(color)
                return color
            } catch {
                NSLog("DefaultsStore: failed to unarchive separatorColor: %@", error.localizedDescription)
                return nil
            }
        }
        set {
            cachedSeparatorColor = .some(newValue)
            if let color = newValue {
                do {
                    self[KeySpecs.separatorColor] = try NSKeyedArchiver.archivedData(
                        withRootObject: color,
                        requiringSecureCoding: true
                    )
                } catch {
                    NSLog("DefaultsStore: failed to archive separatorColor: %@", error.localizedDescription)
                }
            } else {
                self[KeySpecs.separatorColor] = nil
            }
        }
    }

    var separatorStyle: SeparatorStyle {
        get { self[KeySpecs.separatorStyle] }
        set { self[KeySpecs.separatorStyle] = newValue }
    }

    var showAllDisplays: Bool {
        get { self[KeySpecs.showAllDisplays] }
        set { self[KeySpecs.showAllDisplays] = newValue }
    }

    var showAllSpaces: Bool {
        get { self[KeySpecs.showAllSpaces] }
        set { self[KeySpecs.showAllSpaces] = newValue }
    }

    var showLabelsInMissionControl: Bool {
        get { self[KeySpecs.showLabelsInMissionControl] }
        set { self[KeySpecs.showLabelsInMissionControl] = newValue }
    }

    var shrinkIconToFit: Bool {
        get { self[KeySpecs.shrinkIconToFit] }
        set { self[KeySpecs.shrinkIconToFit] = newValue }
    }

    var sizeScale: Double {
        get { self[KeySpecs.sizeScale] }
        set { self[KeySpecs.sizeScale] = newValue }
    }

    var soundName: String {
        get { self[KeySpecs.soundName] }
        set { self[KeySpecs.soundName] = newValue }
    }

    var spaceBadges: [Int: SpaceBadge] {
        get { self[KeySpecs.spaceBadges] }
        set { self[KeySpecs.spaceBadges] = newValue }
    }

    var spaceColors: [Int: SpaceColors] {
        get { self[KeySpecs.spaceColors] }
        set { self[KeySpecs.spaceColors] = newValue }
    }

    var spaceFonts: [Int: SpaceFont] {
        get { self[KeySpecs.spaceFonts] }
        set { self[KeySpecs.spaceFonts] = newValue }
    }

    var spaceIconStyles: [Int: IconStyle] {
        get { self[KeySpecs.spaceIconStyles] }
        set { self[KeySpecs.spaceIconStyles] = newValue }
    }

    var spaceLabels: [Int: String] {
        get { self[KeySpecs.spaceLabels] }
        set { self[KeySpecs.spaceLabels] = newValue }
    }

    var spaceLabelStyles: [Int: IconStyle] {
        get { self[KeySpecs.spaceLabelStyles] }
        set { self[KeySpecs.spaceLabelStyles] = newValue }
    }

    /// Each display's Space order as CGS Space UUIDs, in fullscreen-inclusive
    /// entry position order. Compared against fresh snapshots to detect
    /// Mission Control reorders, so per-Space preferences can follow their
    /// Spaces. Device-local state, not part of settings backups.
    var spaceOrders: [String: [String]] {
        get { self[KeySpecs.spaceOrders] }
        set { self[KeySpecs.spaceOrders] = newValue }
    }

    var spacePickerEmptyIndicator: SpacePickerEmptyIndicator {
        get { self[KeySpecs.spacePickerEmptyIndicator] }
        set { self[KeySpecs.spacePickerEmptyIndicator] = newValue }
    }

    var spacePickerMaxAppIcons: Int {
        get { self[KeySpecs.spacePickerMaxAppIcons].clamped(to: Layout.spacePickerMaxAppIconsRange) }
        set { self[KeySpecs.spacePickerMaxAppIcons] = newValue.clamped(to: Layout.spacePickerMaxAppIconsRange) }
    }

    var spacePickerStyle: SpacePickerStyle {
        get { self[KeySpecs.spacePickerStyle] }
        set { self[KeySpecs.spacePickerStyle] = newValue }
    }

    /// Whether trackpad swipes between Spaces skip the animation. Ignored
    /// with classic switching, which keeps it.
    var instantSwipes: Bool {
        get { self[KeySpecs.instantSwipes] }
        set { self[KeySpecs.instantSwipes] = newValue }
    }

    var leftClickAction: ClickAction {
        get { self[KeySpecs.leftClickAction] }
        set { self[KeySpecs.leftClickAction] = newValue }
    }

    /// The left-click action as Settings shows it. Switching also needs
    /// click-to-switch, so with that turned off a left click switches nothing
    /// and reads as None. Never chosen still reads as switching, since the
    /// first left click offers to turn it on.
    var effectiveLeftClickAction: ClickAction {
        leftClickAction == .switchSpace && clickToSwitchSpacesChoice == false ? .nothing : leftClickAction
    }

    var middleClickAction: ClickAction {
        get { self[KeySpecs.middleClickAction] }
        set { self[KeySpecs.middleClickAction] = newValue }
    }

    var rightClickAction: ClickAction {
        get { self[KeySpecs.rightClickAction] }
        set { self[KeySpecs.rightClickAction] = newValue }
    }

    var spaceSkinTones: [Int: SkinTone] {
        get { self[KeySpecs.spaceSkinTones] }
        set { self[KeySpecs.spaceSkinTones] = newValue }
    }

    var spaceSounds: [Int: String] {
        get { self[KeySpecs.spaceSounds] }
        set { self[KeySpecs.spaceSounds] = newValue }
    }

    var spaceStyleMigrationVersion: Int {
        get { self[KeySpecs.spaceStyleMigrationVersion] }
        set { self[KeySpecs.spaceStyleMigrationVersion] = newValue }
    }

    var spaceSymbolGaps: [Int: Double] {
        get { self[KeySpecs.spaceSymbolGaps] }
        set { self[KeySpecs.spaceSymbolGaps] = newValue }
    }

    var spaceSymbolPositions: [Int: SymbolPosition] {
        get { self[KeySpecs.spaceSymbolPositions] }
        set { self[KeySpecs.spaceSymbolPositions] = newValue }
    }

    var spaceSymbols: [Int: String] {
        get { self[KeySpecs.spaceSymbols] }
        set { self[KeySpecs.spaceSymbols] = newValue }
    }

    var spaceSymbolWraps: [Int: SymbolWrap] {
        get { self[KeySpecs.spaceSymbolWraps] }
        set { self[KeySpecs.spaceSymbolWraps] = newValue }
    }

    var verticalScrollEnabled: Bool {
        get { self[KeySpecs.verticalScrollEnabled] }
        set { self[KeySpecs.verticalScrollEnabled] = newValue }
    }

    // MARK: - Utilities

    /// Resets all keys to their default values.
    func resetAll() {
        invalidateCachedValues()
        Defaults.reset(allKeys)
    }
}
