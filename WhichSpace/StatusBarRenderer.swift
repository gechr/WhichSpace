import Cocoa

/// One entry in the left-click Space picker menu, carrying the icon rendered
/// exactly as it would appear in the status bar.
struct SpacePickerEntry {
    let icon: NSImage
    /// The custom label or localized Desktop name for a regular Space, or
    /// the owning app's name for a fullscreen Space (empty if unknown)
    let title: String
    /// The bare digit that picks this Space while the menu is open, or
    /// empty when the Space number is not a single digit
    let keyEquivalent: String
    let isActive: Bool
    /// The numeric space to activate (nil for fullscreen apps - use spaceID instead)
    let targetSpace: Int?
    /// The CGS space ID (used to find apps on fullscreen spaces)
    let spaceID: Int
    /// One icon per app with windows on this Space, frontmost first, already
    /// capped to the app-icon limit (empty for fullscreen rows)
    let appIcons: [NSImage]
    /// Apps beyond the cap, shown as a "+N" suffix
    let overflowCount: Int
}

/// One hidden Space in the status menu, carrying the icon it had in the
/// status bar.
struct HiddenSpaceEntry {
    let icon: NSImage
    /// Named the same way as in the Space picker
    let title: String
    let spaceID: Int
}

/// Renders status bar icons for the current space state.
///
/// Extracted from AppState to separate icon rendering concerns from space detection.
/// Takes an unowned reference to AppState for reading space data and a DefaultsStore for preferences.
@MainActor
final class StatusBarRenderer {
    /// A fully resolved space slot used by both layout hit-testing and icon rendering.
    private struct ResolvedSlot {
        let displayID: String
        let localIndex: Int
        let globalIndex: Int
        /// The user-visible space number (regular index in local mode,
        /// global index otherwise) used for label templates and badges
        let displayNumber: Int
        let displayLabel: String
        let spaceID: Int
        let isActive: Bool
        let isFullscreen: Bool
    }

    /// Couples a resolved slot with the rendered icon so layout and drawing stay in sync.
    private struct RenderedSlotIcon {
        let slot: ResolvedSlot
        let icon: NSImage
    }

    private struct WindowScanRequest {
        let spaceIDs: [Int]
    }

    private struct FullscreenArtwork {
        let owner: pid_t
        let image: NSImage
        let darkMode: Bool
    }

    /// Captures all state that affects icon rendering so we can detect changes and serve a cached image.
    ///
    /// Preferences are represented by `storeMutationCount` - a token bumped on every
    /// `DefaultsStore` write - instead of the decoded values, so a cache hit doesn't
    /// pay for deserializing and comparing ~30 preference dictionaries. External
    /// (non-store) defaults changes are handled by AppDelegate's Defaults observer,
    /// which calls `invalidateIconCache()`.
    private struct IconCacheKey: Equatable {
        let allDisplaysSpaceInfo: [DisplaySpaceInfo]
        let allSpaceEntries: [SpaceEntry]
        let currentDisplayID: String?
        let currentSpace: Int
        let currentSpaceID: Int
        let fullscreenOwners: [Int: [pid_t]]
        let isDarkMode: Bool
        let isMenuBarDark: Bool
        let shrinkLevel: IconShrinkLevel
        let spacesWithWindows: Set<Int>
        let storeMutationCount: Int
    }

    private unowned let appState: AppState
    private let displaySpaceProvider: DisplaySpaceProvider
    private let store: DefaultsStore

    /// Callback invoked when a background window scan completes and the icon should be refreshed.
    var onIconNeedsUpdate: (() -> Void)?

    /// Resolves a PID to its app icon; replaced in tests, where arbitrary
    /// PIDs have no running application to resolve against. Accessory apps
    /// resolve to nil: a menu bar app's transient panels can pass the window
    /// filter, but the app itself does not live on the Space.
    var appIconResolver: (pid_t) -> NSImage? = { pid in
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular
        else {
            return nil
        }
        return StatusBarRenderer.pickerAppIcon(for: app)
    }

    /// Resolves a window owner to the process whose icon represents it;
    /// replaced in tests for the same reason as `appIconResolver`. Some apps
    /// draw their windows from a helper process, which resolves to the main
    /// app when that is running. Any other process resolves to itself.
    var appOwnerResolver: (pid_t) -> pid_t = { pid in
        guard let owner = NSRunningApplication(processIdentifier: pid),
              owner.activationPolicy != .regular,
              let helperID = owner.bundleIdentifier
        else {
            return pid
        }
        let regularApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let mainID = StatusBarRenderer.mainBundleID(
            forHelper: helperID,
            among: regularApps.compactMap(\.bundleIdentifier)
        )
        guard let mainID, let mainApp = regularApps.first(where: { $0.bundleIdentifier == mainID }) else {
            return pid
        }
        return mainApp.processIdentifier
    }

    /// The most specific bundle ID that the helper's own extends by at least
    /// one component, e.g. `com.example.app` for `com.example.app.helper`.
    /// This is a naming heuristic, chosen because a helper can be installed
    /// outside its main app's bundle. Bundle IDs are case-insensitive.
    static func mainBundleID(forHelper helperID: String, among bundleIDs: [String]) -> String? {
        let helperID = helperID.lowercased()
        return bundleIDs
            .filter { helperID.hasPrefix($0.lowercased() + ".") }
            .max { $0.count < $1.count }
    }

    /// Original fullscreen artwork, independently injectable from the
    /// normalized app icons shown in the Space picker.
    var fullscreenAppIconResolver: (pid_t) -> NSImage? = { pid in
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return nil
        }
        return StatusBarRenderer.appIconArtwork(for: app)
    }

    /// Normalized picker icons keyed by bundle identifier, so the pixel
    /// scan runs once per app rather than on every menu open.
    private static var pickerAppIconCache: [String: NSImage] = [:]

    /// The app's icon normalized to a uniform artwork size, so apps whose
    /// icons bake in different transparent margins still render at the
    /// same visual size in the Space picker.
    static func pickerAppIcon(for app: NSRunningApplication) -> NSImage? {
        guard let icon = appIconArtwork(for: app) else {
            return nil
        }
        let key = app.bundleIdentifier ?? String(app.processIdentifier)
        if let cached = pickerAppIconCache[key] {
            return cached
        }
        let normalized = SpaceIconGenerator.normalizedAppIcon(icon, side: Layout.spacePickerAppIconSize)
        pickerAppIconCache[key] = normalized
        return normalized
    }

    /// The app's original icon artwork. The system image for apps whose
    /// icon is a plain `.icns` file gains small representations that
    /// shrink the artwork onto an opaque plate, and the picker and status
    /// bar draw at exactly those sizes, so the bundled `.icns` is loaded
    /// directly to keep the artwork full-bleed. Apps with an asset
    /// catalog icon (`CFBundleIconName`) keep the system-provided image.
    static func appIconArtwork(for app: NSRunningApplication) -> NSImage? {
        guard let bundleURL = app.bundleURL,
              let bundle = Bundle(url: bundleURL),
              bundle.object(forInfoDictionaryKey: "CFBundleIconName") == nil,
              let iconFile = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
              let url = bundle.url(
                  forResource: (iconFile as NSString).deletingPathExtension,
                  withExtension: "icns"
              ),
              let artwork = NSImage(contentsOf: url)
        else {
            return app.icon
        }
        return artwork
    }

    private static let spacesWithWindowsCacheTTL: TimeInterval = 0.2

    private var backgroundScanTask: Task<Void, Never>?
    private var pendingBackgroundScan: WindowScanRequest?
    private var cachedFullscreenOwners: [Int: [pid_t]] = [:]
    private var cachedFullscreenOwnersPopulated = false
    private var fullscreenArtwork: [Int: [FullscreenArtwork]] = [:]
    /// Picker, layout and shrink-level probes can render the same tile
    /// artwork at several sizes before the status item itself is updated.
    private let fullscreenIconCache: NSCache<NSArray, NSImage> = {
        let cache = NSCache<NSArray, NSImage>()
        cache.countLimit = 64
        return cache
    }()

    private var cachedSpacesWithWindows: Set<Int> = []
    private var cachedSpacesWithWindowsPopulated = false
    private var cachedSpacesWithWindowsSpaceIDs: [Int] = []
    private var cachedSpacesWithWindowsTime: Date = .distantPast

    // MARK: - Icon Cache

    private var cachedIcon: NSImage?
    private var cachedIconKey: IconCacheKey?
    /// The icon with one Space brightened, valid while its base icon is current
    private var cachedHighlight: (base: NSImage, spaceID: Int, icon: NSImage)?
    private var cachedFullIconWidth: Double?
    private var cachedFullIconWidthKey: IconCacheKey?

    init(appState: AppState, displaySpaceProvider: DisplaySpaceProvider, store: DefaultsStore) {
        self.appState = appState
        self.displaySpaceProvider = displaySpaceProvider
        self.store = store
    }

    // MARK: - Public API

    var showAllSpaces: Bool {
        store.showAllSpaces
    }

    var showAllDisplays: Bool {
        store.showAllDisplays
    }

    func statusBarIcon(level: IconShrinkLevel) -> NSImage {
        let key = buildIconCacheKey(level: level)

        if let cachedIcon, cachedIconKey == key {
            return cachedIcon
        }

        let icon = generateStatusBarIcon(isDark: key.isMenuBarDark, level: level)
        cachedIcon = icon
        cachedIconKey = key
        return icon
    }

    /// The status bar icon with an inactive Space brightened while the pointer
    /// is over it. Kept apart from the main cache, so moving the pointer never
    /// counts as a change to the icon itself.
    func statusBarIcon(level: IconShrinkLevel, highlighting spaceID: Int) -> NSImage {
        let base = statusBarIcon(level: level)
        if let cachedHighlight, cachedHighlight.base === base, cachedHighlight.spaceID == spaceID {
            return cachedHighlight.icon
        }
        let icon = generateStatusBarIcon(
            isDark: appState.menuBarDarkModeEnabled, level: level, highlighting: spaceID
        )
        cachedHighlight = (base, spaceID, icon)
        return icon
    }

    /// Measures an eviction candidate without replacing the installed image in the cache.
    func iconWidth(at level: IconShrinkLevel) -> Double {
        generateStatusBarIcon(isDark: appState.menuBarDarkModeEnabled, level: level).size.width
    }

    /// Measures the full icon without disturbing the installed shrink-level
    /// image cache. Recovery checks reuse the width until rendering inputs change.
    func fullSizeIconWidth() -> Double {
        let key = buildIconCacheKey(level: .full)
        if let cachedIcon, cachedIconKey == key {
            return Double(cachedIcon.size.width)
        }
        if let cachedFullIconWidth, cachedFullIconWidthKey == key {
            return cachedFullIconWidth
        }
        let width = Double(generateStatusBarIcon(isDark: key.isMenuBarDark, level: .full).size.width)
        cachedFullIconWidth = width
        cachedFullIconWidthKey = key
        return width
    }

    var fallbackAccessibilityLabel: String? {
        let selection = appState.menuBarDisplays
        guard selection.isFallback else {
            return nil
        }
        return resolveCrossDisplaySlots(selection, level: appState.shrinkLevel).first?.first?.displayLabel
    }

    /// Returns the layout of visible icons in the status bar for the current mode
    func statusBarLayout(level: IconShrinkLevel) -> StatusBarLayout {
        let selection = appState.menuBarDisplays
        if (selection.fallbackDisplay != nil) || (showAllDisplays && level.showsOtherDisplays) {
            let renderedDisplays = renderedCrossDisplayIcons(
                selection,
                darkMode: appState.menuBarDarkModeEnabled,
                level: level
            )
            guard !renderedDisplays.isEmpty else {
                return .empty
            }

            var iconSlots: [StatusBarIconSlot] = []
            var xOffset: Double = 0

            for (displayIndex, displayIcons) in renderedDisplays.enumerated() {
                if displayIndex > 0 {
                    xOffset += Layout.displaySeparatorWidth
                }
                for rendered in displayIcons {
                    iconSlots.append(StatusBarIconSlot(
                        startX: xOffset,
                        width: rendered.icon.size.width,
                        label: rendered.slot.displayLabel,
                        targetSpace: rendered.slot.isFullscreen ? nil : rendered.slot.globalIndex,
                        spaceID: rendered.slot.spaceID
                    ))
                    xOffset += rendered.icon.size.width
                }
            }

            return StatusBarLayout(slots: iconSlots)
        }

        // Once shrinking has taken the per-Space slots away the icon is a
        // single glyph with nothing to hit test. Reporting no slots routes a
        // left click to the Space picker menu, the same fallback single-icon
        // mode uses, so every Space stays reachable without growing the icon
        // back under a menu bar that had no room for it.
        if showAllSpaces, level.showsInactiveSpaces {
            let renderedIcons = renderedDisplayIcons(darkMode: appState.menuBarDarkModeEnabled, level: level)
            guard !renderedIcons.isEmpty else {
                return .empty
            }

            var xOffset: Double = 0
            let iconSlots = renderedIcons.map { rendered in
                let iconSlot = StatusBarIconSlot(
                    startX: xOffset,
                    width: rendered.icon.size.width,
                    label: rendered.slot.displayLabel,
                    targetSpace: rendered.slot.isFullscreen ? nil : rendered.slot.globalIndex,
                    spaceID: rendered.slot.spaceID
                )
                xOffset += rendered.icon.size.width
                return iconSlot
            }
            return StatusBarLayout(slots: iconSlots)
        }

        return .empty
    }

    /// Returns one entry per Space on the represented display for the left-click
    /// picker menu shown in single-icon mode. Icons render exactly as they
    /// would in the status bar. Hide filters don't apply: their menu options
    /// are only offered in multi-space modes, and the picker exists to reach
    /// Spaces the bar isn't showing.
    func spacePickerEntries() -> [SpacePickerEntry] {
        let renderedIcons = renderedDisplayIcons(
            on: appState.menuBarDisplays.fallbackDisplay,
            darkMode: appState.darkModeEnabled,
            includeHidden: true
        )
        let cap = store.spacePickerMaxAppIcons
        // Name mode and a cap of 0 both leave nothing to scan for
        let wantsIcons = cap > 0 && store.spacePickerStyle != .name
        var ownersBySpace: [Int: [pid_t]] = [:]
        if wantsIcons {
            let regularSpaceIDs = renderedIcons.filter { !$0.slot.isFullscreen }.map(\.slot.spaceID)
            ownersBySpace = displaySpaceProvider.windowOwnerPIDs(forSpaceIDs: regularSpaceIDs)
        }
        let desktopCount = desktopCount
        let shortcutKeys = Array("1234567890abcdef")
        return renderedIcons.map { rendered in
            // An app and its helper can both own windows on the same Space
            var seen: Set<pid_t> = []
            let icons = (ownersBySpace[rendered.slot.spaceID] ?? [])
                .map(appOwnerResolver)
                .filter { seen.insert($0).inserted }
                .compactMap(appIconResolver)
            let (shown, overflow) = Self.capped(icons, limit: cap)
            return SpacePickerEntry(
                icon: rendered.icon,
                title: pickerTitle(for: rendered.slot, desktopCount: desktopCount),
                keyEquivalent: !rendered.slot.isFullscreen && (1 ... shortcutKeys.count)
                    .contains(rendered.slot.displayNumber)
                    ? String(shortcutKeys[rendered.slot.displayNumber - 1])
                    : "",
                isActive: rendered.slot.isActive,
                targetSpace: rendered.slot.isFullscreen ? nil : rendered.slot.globalIndex,
                spaceID: rendered.slot.spaceID,
                appIcons: shown,
                overflowCount: overflow
            )
        }
    }

    /// Returns one entry per hidden Space, across every display.
    func hiddenSpaceEntries() -> [HiddenSpaceEntry] {
        let hidden = appState.hiddenSpaceIDs
        guard !hidden.isEmpty else {
            return []
        }
        let desktopCount = desktopCount
        return appState.allDisplaysSpaceInfo
            .flatMap { renderedDisplayIcons(on: $0, darkMode: appState.darkModeEnabled, includeHidden: true) }
            .filter { hidden.contains($0.slot.spaceID) }
            .map { rendered in
                HiddenSpaceEntry(
                    icon: rendered.icon,
                    title: pickerTitle(for: rendered.slot, desktopCount: desktopCount),
                    spaceID: rendered.slot.spaceID
                )
            }
    }

    /// Mission Control numbers Desktops only once there are two, so a lone
    /// Desktop across all displays keeps the bare name.
    private var desktopCount: Int {
        appState.allDisplaysSpaceInfo.reduce(0) { $0 + $1.regularSpaceCount }
    }

    private func pickerTitle(for slot: ResolvedSlot, desktopCount: Int) -> String {
        if slot.isFullscreen {
            return fullscreenAppName(forSpaceID: slot.spaceID) ?? ""
        }
        if let label = SpacePreferences.label(forSpace: slot.localIndex, display: slot.displayID, store: store) {
            return LabelTemplate.resolve(label, space: slot.displayNumber)
        }
        return desktopCount == 1
            ? Localization.labelDesktop
            : String(format: Localization.labelDesktopNumber, slot.displayNumber)
    }

    /// Splits an ordered list at the app-icon cap: the leading items shown
    /// as icons and the count folded into the "+N" overflow.
    nonisolated static func capped<Element>(_ items: [Element], limit: Int) -> (shown: [Element], overflow: Int) {
        (Array(items.prefix(limit)), max(0, items.count - limit))
    }

    /// Renders the icon for any (space, display) pair for the settings
    /// window. Space 0 renders the default-style template, whose
    /// preferences always live in the shared maps. A nil display renders
    /// the shared "All" scope, numbered like the primary display so the
    /// rows mirror one real arrangement.
    ///
    /// `overrides` replaces individual preference reads for the hover
    /// preview; the status bar render path never passes them.
    ///
    /// `sizeScale` is a percentage of the status bar rendering; the returned
    /// image is handler-backed, so enlarged copies re-render their content at
    /// the destination scale instead of interpolating a small bitmap.
    ///
    /// `labelLimit` cuts the label to that many characters and an ellipsis,
    /// for a caller with less room than the status bar.
    func settingsIcon(
        forSpace space: Int,
        display displayID: String?,
        sizeScale: Double = 100,
        // swiftlint:disable:next discouraged_optional_boolean
        darkMode: Bool? = nil,
        labelLimit: Int? = nil,
        overrides: IconPreviewOverrides? = nil
    ) -> NSImage {
        let isTemplate = space == SpacePreferences.defaultStyleSpace
        let labels = isTemplate ? store.spaceLabels : fetchLabels(displayID: displayID ?? "")
        let displayInfo = displayID == nil
            ? appState.allDisplaysSpaceInfo.first
            : appState.allDisplaysSpaceInfo.first { $0.displayID == displayID }
        let entry: SpaceEntry? = displayInfo.flatMap {
            $0.entries.indices.contains(space - 1) ? $0.entries[space - 1] : nil
        }

        let displayNumber: Int = if isTemplate {
            1
        } else if let displayInfo {
            if let entry {
                store.localSpaceNumbers
                    ? (entry.regularIndex ?? space)
                    : Self.globalIndex(entry: entry, globalStartIndex: displayInfo.globalStartIndex)
            } else {
                Self.placeholderNumber(atPosition: space, on: displayInfo, localNumbers: store.localSpaceNumbers)
            }
        } else {
            space
        }

        // Preference getters and fetchLabels resolve through the default
        // style template, so a Space without its own values - existing or
        // not yet created - renders the template while keeping its number.
        let label: String = if let entry {
            displayLabel(
                entry: entry,
                displayNumber: displayNumber,
                localIndex: space,
                labels: labels,
                isFullscreen: entry.label == Labels.fullscreen
            )
        } else if let custom = labels[space], !custom.isEmpty {
            LabelTemplate.resolve(custom, space: displayNumber)
        } else {
            String(displayNumber)
        }

        let spec = resolveIconSpec(
            forSpace: space,
            spaceID: entry?.id ?? 0,
            displayNumber: displayNumber,
            label: labelLimit.map { Self.shortened(label, to: $0) } ?? label,
            labels: labels,
            displayID: isTemplate ? nil : displayID,
            darkMode: darkMode ?? appState.darkModeEnabled,
            overrides: overrides
        )
        let base = render(spec)
        guard sizeScale != 100 else {
            return base
        }
        let factor = sizeScale / 100
        let size = NSSize(width: base.size.width * factor, height: base.size.height * factor)
        return NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            return true
        }
    }

    /// Marks window occupancy stale after a Space snapshot changes.
    ///
    /// Keep populated data available so the next render can return it immediately
    /// while refreshing in the background. Clearing it here would make every Space
    /// transition repeat the synchronous first-load window scan on the main actor.
    func spaceSnapshotDidChange() {
        cachedSpacesWithWindowsTime = .distantPast
        cachedFullscreenOwners = [:]
        cachedFullscreenOwnersPopulated = false
        if !fullscreenArtwork.isEmpty {
            let entries = appState.allDisplaysSpaceInfo.flatMap(\.entries) + appState.allSpaceEntries
            let live = Set(entries.lazy.filter { $0.label == Labels.fullscreen }.map(\.id))
            fullscreenArtwork = fullscreenArtwork.filter { live.contains($0.key) }
        }
        invalidateIconCache()
    }

    /// Invalidates only the icon cache (call when preferences change)
    func invalidateIconCache() {
        cachedIcon = nil
        cachedIconKey = nil
        cachedHighlight = nil
        cachedFullIconWidth = nil
        cachedFullIconWidthKey = nil
    }

    /// Refreshes window data in the background without dropping the current
    /// cache. Used when a trigger fired but the space state is unchanged -
    /// the window layout may still have moved between spaces.
    func refreshSpacesWithWindows() {
        guard store.hideEmptySpaces, cachedSpacesWithWindowsPopulated else {
            return
        }
        scheduleBackgroundWindowScan(forSpaceIDs: cachedSpacesWithWindowsSpaceIDs)
    }

    // MARK: - Icon Cache Helpers

    private func buildIconCacheKey(level: IconShrinkLevel) -> IconCacheKey {
        IconCacheKey(
            allDisplaysSpaceInfo: appState.allDisplaysSpaceInfo,
            allSpaceEntries: appState.allSpaceEntries,
            currentDisplayID: appState.currentDisplayID,
            currentSpace: appState.currentSpace,
            currentSpaceID: appState.currentSpaceID,
            fullscreenOwners: fullscreenOwners(),
            isDarkMode: appState.darkModeEnabled,
            isMenuBarDark: appState.menuBarDarkModeEnabled,
            shrinkLevel: level,
            spacesWithWindows: cachedSpacesWithWindows,
            storeMutationCount: store.mutationCount
        )
    }

    /// The owner PIDs when the fullscreen icon style needs them, empty
    /// otherwise so the icon cache key does not churn on owner changes the
    /// rendering never reads.
    private func fullscreenOwners() -> [Int: [pid_t]] {
        guard store.fullscreenIconStyle == .appIcon else {
            return [:]
        }
        return scanFullscreenOwners()
    }

    /// Returns the owning apps in tile order for each fullscreen Space, scanning at most
    /// once per snapshot: fullscreen membership only changes with topology,
    /// which routes through `spaceSnapshotDidChange()`.
    private func scanFullscreenOwners() -> [Int: [pid_t]] {
        if !cachedFullscreenOwnersPopulated {
            let displayed = appState.allDisplaysSpaceInfo.flatMap(\.entries)
            let entries = displayed.isEmpty ? appState.allSpaceEntries : displayed
            var unresolved: [Int] = []
            for entry in entries where entry.label == Labels.fullscreen {
                if !entry.tileOwners.isEmpty {
                    cachedFullscreenOwners[entry.id] = entry.tileOwners
                } else if !entry.hasOnlyExcludedTileOwners {
                    unresolved.append(entry.id)
                }
            }
            if !unresolved.isEmpty {
                let scanned = displaySpaceProvider.fullscreenOwnerPIDs(forSpaceIDs: unresolved)
                cachedFullscreenOwners.merge(scanned.mapValues { [$0] }) { existing, _ in existing }
            }
            cachedFullscreenOwnersPopulated = true
        }
        return cachedFullscreenOwners
    }

    func fullscreenAppIcons(
        forSpaceID spaceID: Int,
        bundleIdentifier: (pid_t) -> String? = FullscreenSpaceOwners.bundleIdentifier(for:)
    ) -> [NSImage] {
        guard store.fullscreenIconStyle == .appIcon else {
            return []
        }
        let previous = fullscreenArtwork[spaceID] ?? []
        // WindowServer can clear the tile owners before removing their Space.
        guard let owners = scanFullscreenOwners()[spaceID] else {
            return previous.map(\.image)
        }
        let artwork: [FullscreenArtwork] = FullscreenSpaceOwners.uniqueAppValues(
            for: Array(owners.prefix(2)), bundleIdentifier: bundleIdentifier
        ) { owner in
            let cached = previous.first { $0.owner == owner }
            if let cached, cached.darkMode == appState.darkModeEnabled {
                return cached
            }
            if let image = fullscreenAppIconResolver(owner) {
                return FullscreenArtwork(owner: owner, image: image, darkMode: appState.darkModeEnabled)
            }
            return cached
        }
        fullscreenArtwork[spaceID] = artwork
        return artwork.map(\.image)
    }

    /// The localized name of the app occupying a fullscreen space, or nil
    /// when the owner is unknown or no longer running. Unlike the icon this
    /// ignores the fullscreen icon style: the picker names the app even when
    /// the bar shows the glyph.
    private func fullscreenAppName(forSpaceID spaceID: Int) -> String? {
        guard let pid = scanFullscreenOwners()[spaceID]?.first else {
            return nil
        }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }

    /// Picks the rendering for the mode the user chose, narrowed by how far
    /// the icon has had to shrink. Padding and size go first, followed by
    /// custom labels, inactive Spaces and other displays.
    private func generateStatusBarIcon(
        isDark: Bool, level: IconShrinkLevel, highlighting spaceID: Int? = nil
    ) -> NSImage {
        // Show all displays mode takes precedence (shows spaces from all displays with separators)
        let selection = appState.menuBarDisplays
        if !selection.displays.isEmpty, selection.isFallback || (showAllDisplays && level.showsOtherDisplays) {
            return generateCrossDisplayIcon(selection, darkMode: isDark, level: level, highlighting: spaceID)
        }

        // Show all spaces mode (shows all spaces from current display only)
        if showAllSpaces, level.showsInactiveSpaces, !appState.allSpaceEntries.isEmpty {
            return generateCombinedIcon(darkMode: isDark, level: level, highlighting: spaceID)
        }

        return generateCurrentSpaceIcon(darkMode: isDark, level: level)
    }

    // MARK: - Icon Generation

    /// Renders the single icon for the current space, resolving any custom
    /// label template with the user-visible space number
    private func generateCurrentSpaceIcon(darkMode: Bool, level: IconShrinkLevel) -> NSImage {
        let labels = fetchLabels(displayID: appState.currentDisplayID ?? "")
        let displayNumber = appState.currentSpaceDisplayNumber
        let rawLabel = level.usesCustomStyling
            ? labels[appState.currentSpace].flatMap { $0.isEmpty ? nil : $0 }
            : nil
        let label = rawLabel.map { LabelTemplate.resolve($0, space: displayNumber) }
            ?? appState.currentSpaceLabel
        let spec = resolveIconSpec(
            forSpace: appState.currentSpace,
            spaceID: appState.currentSpaceID,
            displayNumber: displayNumber,
            label: label,
            labels: labels,
            displayID: appState.currentDisplayID,
            darkMode: darkMode,
            level: level
        )
        return render(spec, nativeTint: spec.supportsNativeTint)
    }

    private func renderedDisplayIcons(
        on display: DisplaySpaceInfo? = nil,
        darkMode: Bool,
        includeHidden: Bool = false,
        level: IconShrinkLevel = .full,
        nativeTint: Bool = false
    ) -> [RenderedSlotIcon] {
        renderSlotGroups(
            [resolveDisplaySlots(on: display, includeHidden: includeHidden, level: level)],
            darkMode: darkMode,
            level: level,
            nativeTint: nativeTint
        ).flatMap(\.self)
    }

    private func renderedCrossDisplayIcons(
        _ selection: MenuBarDisplaySelection,
        darkMode: Bool,
        level: IconShrinkLevel,
        nativeTint: Bool = false
    ) -> [[RenderedSlotIcon]] {
        renderSlotGroups(
            resolveCrossDisplaySlots(selection, level: level),
            darkMode: darkMode,
            level: level,
            nativeTint: nativeTint
        )
    }

    /// Decide for the entire strip before drawing any slot, so a fallback
    /// preserves every configured color. Only visible separators matter.
    private func renderSlotGroups(
        _ groups: [[ResolvedSlot]],
        darkMode: Bool,
        level: IconShrinkLevel,
        nativeTint: Bool
    ) -> [[RenderedSlotIcon]] {
        let specs = groups.map { slots in
            let labels = slots.first.map { fetchLabels(displayID: $0.displayID) } ?? [:]
            return slots.map { slot in
                resolveIconSpec(
                    forSpace: slot.localIndex,
                    spaceID: slot.spaceID,
                    displayNumber: slot.displayNumber,
                    label: slot.displayLabel,
                    labels: labels,
                    displayID: slot.displayID,
                    darkMode: darkMode,
                    level: level
                )
            }
        }
        let useTint = nativeTint
            && (groups.count < 2 || store.separatorStyle == .blank || store.separatorColor == nil)
            && specs.joined().allSatisfy(\.supportsNativeTint)
        return zip(groups, specs).map { slots, specs in
            zip(slots, specs).map { slot, spec in
                RenderedSlotIcon(slot: slot, icon: render(spec, nativeTint: useTint))
            }
        }
    }

    private func opacity(of slot: ResolvedSlot, highlighting spaceID: Int?) -> Double {
        let inactive = store.inactiveSpaceOpacity / 100
        if slot.isActive {
            return 1
        }
        return slot.spaceID == spaceID ? inactive + (1 - inactive) * Layout.highlightStrength : inactive
    }

    private func generateCombinedIcon(
        darkMode: Bool, level: IconShrinkLevel, highlighting spaceID: Int?
    ) -> NSImage {
        let renderedIcons = renderedDisplayIcons(
            darkMode: darkMode,
            level: level,
            nativeTint: true
        )

        // If no spaces to show, show just the current space
        guard !renderedIcons.isEmpty else {
            return generateCurrentSpaceIcon(darkMode: darkMode, level: level)
        }

        let totalWidth = renderedIcons.reduce(0) { $0 + $1.icon.size.width }
        let imageSize = NSSize(width: totalWidth, height: Layout.statusItemHeight)
        let opacities = renderedIcons.map { opacity(of: $0.slot, highlighting: spaceID) }
        let image = Self.drawDeferred(size: imageSize) {
            var xOffset: Double = 0
            for (rendered, opacity) in zip(renderedIcons, opacities) {
                let drawRect = NSRect(
                    x: xOffset,
                    y: 0,
                    width: rendered.icon.size.width,
                    height: Layout.statusItemHeight
                )

                rendered.icon.draw(
                    in: drawRect,
                    from: NSRect(origin: .zero, size: rendered.icon.size),
                    operation: .sourceOver,
                    fraction: opacity
                )
                xOffset += rendered.icon.size.width
            }
        }
        image.isTemplate = renderedIcons.allSatisfy(\.icon.isTemplate)
        return image
    }

    private func generateCrossDisplayIcon(
        _ selection: MenuBarDisplaySelection, darkMode: Bool, level: IconShrinkLevel, highlighting spaceID: Int?
    ) -> NSImage {
        let renderedDisplays = renderedCrossDisplayIcons(
            selection,
            darkMode: darkMode,
            level: level,
            nativeTint: true
        )

        // If no spaces to show at all, return single icon
        guard !renderedDisplays.isEmpty else {
            return generateCurrentSpaceIcon(darkMode: darkMode, level: level)
        }

        // Calculate total width: spaces + separators between displays
        let totalSpacesWidth = renderedDisplays
            .flatMap(\.self)
            .reduce(0) { $0 + $1.icon.size.width }
        let separatorCount = max(0, renderedDisplays.count - 1)
        let totalWidth = totalSpacesWidth + Double(separatorCount) * Layout.displaySeparatorWidth

        let imageSize = NSSize(width: totalWidth, height: Layout.statusItemHeight)
        let opacities = renderedDisplays.map { $0.map { opacity(of: $0.slot, highlighting: spaceID) } }
        let isTemplate = renderedDisplays.flatMap(\.self).allSatisfy(\.icon.isTemplate)
        let separatorColor = isTemplate ? NSColor.black.withAlphaComponent(0.6)
            : store.separatorColor ?? IconColors.defaultSeparator(darkMode: darkMode)
        let separatorStyle = store.separatorStyle
        let image = Self.drawDeferred(size: imageSize) {
            var xOffset: Double = 0

            for (displayIndex, displayIcons) in renderedDisplays.enumerated() {
                if displayIndex > 0 {
                    Self.drawDisplaySeparator(at: xOffset, color: separatorColor, style: separatorStyle)
                    xOffset += Layout.displaySeparatorWidth
                }

                for (rendered, opacity) in zip(displayIcons, opacities[displayIndex]) {
                    let drawRect = NSRect(
                        x: xOffset,
                        y: 0,
                        width: rendered.icon.size.width,
                        height: Layout.statusItemHeight
                    )

                    rendered.icon.draw(
                        in: drawRect,
                        from: NSRect(origin: .zero, size: rendered.icon.size),
                        operation: .sourceOver,
                        fraction: opacity
                    )

                    xOffset += rendered.icon.size.width
                }
            }
        }
        image.isTemplate = isTemplate
        return image
    }

    /// Fully resolved inputs for one space icon, computed from preferences
    /// before any drawing happens.
    private struct IconSpec {
        let text: String
        let colors: SpaceColors?
        let font: NSFont?
        let style: IconStyle
        let symbol: String?
        let skinTone: SkinTone
        let badge: SpaceBadge?
        /// Fullscreen artwork in left-to-right tile order.
        let appIcons: [NSImage]
        let darkMode: Bool
        /// True only when text came from a user label; a symbol combines
        /// with a custom label but never with the plain space number
        let hasCustomLabel: Bool
        let symbolPosition: SymbolPosition
        let symbolWrap: SymbolWrap
        /// Gap between symbol and label in points at 100% scale
        let symbolGap: Double
        /// Horizontal padding percentage; a shrunk icon gives up its padding
        /// before it gives up a Space
        let paddingScale: Double
        let sizeScale: Double

        /// Explicit colors, including inherited defaults, remain user artwork.
        var supportsNativeTint: Bool {
            guard style.isFilled, colors == nil, appIcons.isEmpty,
                  !text.containsEmoji, badge?.character.containsEmoji != true
            else {
                return false
            }
            guard let symbol else {
                return true
            }
            // Only symbols inside the fill can share the label's cutout.
            return hasCustomLabel && !symbol.containsEmoji
                && style.combinedSymbolLayout(for: symbolWrap) == .insideLabel
        }
    }

    /// Resolves preferences and preview overrides into final rendering
    /// inputs, so drawing needs no further preference reads.
    ///
    /// A shrunk level drops the per-Space label, symbol and badge and renders
    /// the Space number alone. That is both narrower and cheaper: the
    /// preference lookups behind those values are never made. Style and colors
    /// are kept, because a one-character icon is the same width whatever its
    /// shape, so dropping them would cost recognisability and save nothing.
    private func resolveIconSpec(
        forSpace space: Int,
        spaceID: Int,
        displayNumber: Int,
        label: String,
        labels: [Int: String],
        displayID: String?,
        darkMode: Bool,
        level: IconShrinkLevel = .full,
        overrides: IconPreviewOverrides? = nil
    ) -> IconSpec {
        let labels = level.usesCustomStyling ? labels : [:]
        let paddingScale = min(level.paddingScaleOverride ?? store.paddingScale, store.paddingScale)
        // A number style preview forces the plain number, which never
        // combines with a label or symbol; committing the style clears both
        let isStylePreview = overrides?.style != nil
        let hasCustomLabel = !isStylePreview && labels[space]?.isEmpty == false
        let symbolPosition = overrides?.symbolPosition ?? SpacePreferences.symbolPosition(
            forSpace: space, display: displayID, store: store
        ) ?? .left
        let symbolWrap = overrides?.symbolWrap ?? SpacePreferences.symbolWrap(
            forSpace: space, display: displayID, store: store
        ) ?? .inside
        let symbolGapScale = SpacePreferences.symbolGap(
            forSpace: space, display: displayID, store: store
        ) ?? Layout.defaultSymbolGapScale
        let symbolGap = Layout.maxSymbolGap * symbolGapScale / 100.0

        var colors = SpacePreferences.colors(forSpace: space, display: displayID, store: store)
        let style: IconStyle
        let font: NSFont?
        let resolvedLabel = isStylePreview
            ? nil
            : labels[space].flatMap { $0.isEmpty ? nil : $0 }
            .map { LabelTemplate.resolve($0, space: displayNumber) }
        if let overrideStyle = overrides?.style {
            style = overrideStyle
            font = overrides?.font
                ?? SpacePreferences.font(forSpace: space, display: displayID, store: store)?.font
        } else if let overrideLabelStyle = overrides?.labelStyle {
            style = Self.renderStyle(for: overrideLabelStyle, labelLength: resolvedLabel?.count ?? 1)
            let userFont = overrides?.font
                ?? SpacePreferences.font(forSpace: space, display: displayID, store: store)?.font
            font = (resolvedLabel?.count ?? 0) > 1 && userFont == nil
                ? NSFont.boldSystemFont(ofSize: Layout.baseFontSizeSmall)
                : userFont
        } else if let resolvedLabel {
            let labelStyle = SpacePreferences.labelStyle(
                forSpace: space, display: displayID, store: store
            ) ?? .square
            style = Self.renderStyle(for: labelStyle, labelLength: resolvedLabel.count)
            let userFont = overrides?.font
                ?? SpacePreferences.font(forSpace: space, display: displayID, store: store)?.font
            font = resolvedLabel.count > 1 && userFont == nil
                ? NSFont.boldSystemFont(ofSize: Layout.baseFontSizeSmall)
                : userFont
        } else {
            style = SpacePreferences.iconStyle(forSpace: space, display: displayID, store: store) ?? .square
            font = overrides?.font
                ?? SpacePreferences.font(forSpace: space, display: displayID, store: store)?.font
        }

        // Color overrides merge with the stored colors: one channel is
        // replaced, missing channels fill from stored values or the defaults,
        // matching what committing the hovered swatch would store
        if let overrides {
            let defaults = IconColors.filledColors(darkMode: darkMode)
            if let full = overrides.colors {
                colors = full
            }
            if let foreground = overrides.foreground {
                colors = SpaceColors(
                    foreground: foreground,
                    background: colors?.background ?? defaults.background,
                    symbol: colors?.symbol,
                    symbolBackground: colors?.symbolBackground
                )
            }
            if let background = overrides.background {
                colors = SpaceColors(
                    foreground: colors?.foreground ?? defaults.foreground,
                    background: background,
                    symbol: colors?.symbol,
                    symbolBackground: colors?.symbolBackground
                )
            }
            if let symbolColor = overrides.symbolColor {
                colors = SpaceColors(
                    foreground: colors?.foreground ?? defaults.foreground,
                    background: colors?.background ?? defaults.background,
                    symbol: symbolColor,
                    symbolBackground: colors?.symbolBackground
                )
            }
            if let symbolBackground = overrides.symbolBackground {
                colors = SpaceColors(
                    foreground: colors?.foreground ?? defaults.foreground,
                    background: colors?.background ?? defaults.background,
                    symbol: colors?.symbol,
                    symbolBackground: symbolBackground
                )
            }
            if overrides.clearSymbolBackground, let current = colors {
                colors = SpaceColors(
                    foreground: current.foreground,
                    background: current.background,
                    symbol: current.symbol,
                    symbolBackground: nil
                )
            }
        }

        // Fullscreen spaces show the owning app's icon (or "F" when the
        // letter style is chosen or the owner is unknown), never a symbol
        // or badge
        if label == Labels.fullscreen {
            return IconSpec(
                text: Labels.fullscreen,
                colors: colors,
                font: font,
                style: style,
                symbol: nil,
                skinTone: .default,
                badge: nil,
                appIcons: fullscreenAppIcons(forSpaceID: spaceID),
                darkMode: darkMode,
                hasCustomLabel: false,
                symbolPosition: symbolPosition,
                symbolWrap: symbolWrap,
                symbolGap: symbolGap,
                paddingScale: paddingScale,
                sizeScale: level.sizeScale(for: store.sizeScale)
            )
        }

        // A number-style preview and a clear preview suppress the stored
        // symbol, as committing them does. The badge is only suppressed by
        // the shrink level: committing a number style keeps the badge, so
        // its preview must too.
        let readsStoredSymbol = level.usesCustomStyling
            && !isStylePreview
            && overrides?.clearSymbol != true
        let symbol = overrides?.symbol ?? (readsStoredSymbol
            ? SpacePreferences.symbol(forSpace: space, display: displayID, store: store)
            : nil)
        let rawBadge = level.usesCustomStyling
            ? SpacePreferences.badge(forSpace: space, display: displayID, store: store)
            : nil
        var badge = rawBadge.map { Self.resolveBadge($0, space: displayNumber) }
        // A position preview keeps the stored character; without one there
        // is no badge to move, matching what committing the position does
        if let position = overrides?.badgePosition, let current = badge {
            badge = SpaceBadge(character: current.character, position: position)
        }

        let skinTone = symbol == nil
            ? SkinTone.default
            : overrides?.skinTone
            ?? SpacePreferences.skinTone(forSpace: space, display: displayID, store: store) ?? .default

        return IconSpec(
            text: isStylePreview ? String(displayNumber) : label,
            colors: colors,
            font: font,
            style: style,
            symbol: symbol,
            skinTone: skinTone,
            badge: badge,
            appIcons: [],
            darkMode: darkMode,
            hasCustomLabel: hasCustomLabel,
            symbolPosition: symbolPosition,
            symbolWrap: symbolWrap,
            symbolGap: symbolGap,
            paddingScale: paddingScale,
            sizeScale: level.sizeScale(for: store.sizeScale)
        )
    }

    /// Draws a fully resolved spec, dispatching to SpaceIconGenerator.
    private func render(_ spec: IconSpec, nativeTint: Bool = false) -> NSImage {
        if !spec.appIcons.isEmpty {
            let key: NSArray = [spec.appIcons, spec.sizeScale, spec.paddingScale, spec.darkMode]
            if let image = fullscreenIconCache.object(forKey: key) {
                return image
            }
            let image = SpaceIconGenerator.generateAppIcon(
                spec.appIcons,
                sizeScale: spec.sizeScale,
                paddingScale: spec.paddingScale
            )
            fullscreenIconCache.setObject(image, forKey: key)
            return image
        }
        if let symbol = spec.symbol, !spec.hasCustomLabel {
            return SpaceIconGenerator.generateSymbolIcon(
                symbolName: symbol,
                darkMode: spec.darkMode,
                customColors: spec.colors,
                skinTone: spec.skinTone,
                sizeScale: spec.sizeScale,
                paddingScale: spec.paddingScale
            )
        }
        let colors = nativeTint ? SpaceColors(foreground: .clear, background: .black) : spec.colors
        let image: NSImage = if let symbol = spec.symbol {
            SpaceIconGenerator.generateCombinedIcon(
                text: spec.text,
                symbolName: symbol,
                position: spec.symbolPosition,
                wrap: spec.symbolWrap,
                gap: spec.symbolGap,
                darkMode: spec.darkMode,
                customColors: colors,
                customFont: spec.font,
                style: spec.style,
                skinTone: spec.skinTone,
                sizeScale: spec.sizeScale,
                paddingScale: spec.paddingScale,
                badge: spec.badge
            )
        } else {
            SpaceIconGenerator.generateIcon(
                for: spec.text,
                darkMode: spec.darkMode,
                customColors: colors,
                customFont: spec.font,
                style: spec.style,
                sizeScale: spec.sizeScale,
                paddingScale: spec.paddingScale,
                badge: spec.badge
            )
        }
        image.isTemplate = nativeTint
        return image
    }

    /// Creates an NSImage whose drawing block runs at display time, so the
    /// composite renders at the destination's backing scale and colorspace
    /// (matching the single-icon path - a fixed-scale bitmap would blur on
    /// 1x displays and color-shift on wide-gamut ones).
    ///
    /// The block runs at display time, so callers must resolve all
    /// rendering inputs eagerly and capture only values.
    private static func drawDeferred(size: CGSize, draw: @escaping () -> Void) -> NSImage {
        NSImage(size: size, flipped: false) { _ in
            draw()
            return true
        }
    }

    /// Draws the separator between displays: a stroked vertical line for
    /// `.line`, otherwise the style's glyph centered in the separator slot.
    private static func drawDisplaySeparator(at xOffset: Double, color: NSColor, style: SeparatorStyle) {
        guard let glyph = style.glyph else {
            color.setStroke()

            let centerX = xOffset + Layout.displaySeparatorWidth / 2
            let path = NSBezierPath()
            path.move(to: NSPoint(x: centerX, y: 3))
            path.line(to: NSPoint(x: centerX, y: Layout.statusItemHeight - 3))
            path.lineWidth = 1.0
            path.stroke()
            return
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: Layout.separatorGlyphFontSize),
            .foregroundColor: color,
        ]
        let size = (glyph as NSString).size(withAttributes: attributes)
        let origin = NSPoint(
            x: xOffset + (Layout.displaySeparatorWidth - size.width) / 2,
            y: (Layout.statusItemHeight - size.height) / 2
        )
        (glyph as NSString).draw(at: origin, withAttributes: attributes)
    }

    // MARK: - Filtering Helpers

    /// Returns cached spaces with windows, scheduling a background refresh when the cache is stale.
    ///
    /// On the very first call (cache never populated) a synchronous scan is performed to avoid
    /// showing incorrect state. Subsequent stale reads return old data immediately so the main
    /// thread never blocks on `CGWindowListCopyWindowInfo`. When the background scan completes
    /// the icon cache is invalidated, causing the next `statusBarIcon` access to re-render.
    private func getCachedSpacesWithWindows(forSpaceIDs spaceIDs: [Int]) -> Set<Int> {
        let now = Date()
        let cacheValid = cachedSpacesWithWindowsSpaceIDs == spaceIDs &&
            now.timeIntervalSince(cachedSpacesWithWindowsTime) < Self.spacesWithWindowsCacheTTL

        if !cacheValid {
            if cachedSpacesWithWindowsPopulated {
                // Stale data exists - return it immediately and refresh in background
                scheduleBackgroundWindowScan(forSpaceIDs: spaceIDs)
            } else {
                // First call: populate synchronously so we have valid data to return
                cachedSpacesWithWindows = displaySpaceProvider.spacesWithWindows(forSpaceIDs: spaceIDs)
                cachedSpacesWithWindowsTime = now
                cachedSpacesWithWindowsSpaceIDs = spaceIDs
                cachedSpacesWithWindowsPopulated = true
            }
        }
        return cachedSpacesWithWindows
    }

    /// Runs `spacesWithWindows` on a background thread and updates the cache on completion.
    private func scheduleBackgroundWindowScan(forSpaceIDs spaceIDs: [Int]) {
        guard backgroundScanTask == nil else {
            pendingBackgroundScan = WindowScanRequest(spaceIDs: spaceIDs)
            return
        }

        let provider = displaySpaceProvider
        backgroundScanTask = Task { [weak self] in
            let result = await Task.detached {
                provider.spacesWithWindows(forSpaceIDs: spaceIDs)
            }.value

            guard let self else {
                return
            }

            // Drop a cancelled scan's result but still run the bookkeeping -
            // returning here would leave `backgroundScanTask` set and wedge
            // the single-flight queue permanently
            finishBackgroundWindowScan(result, forSpaceIDs: spaceIDs, cancelled: Task.isCancelled)
        }
    }

    private func finishBackgroundWindowScan(_ result: Set<Int>, forSpaceIDs spaceIDs: [Int], cancelled: Bool) {
        backgroundScanTask = nil
        let pendingRequest = pendingBackgroundScan
        pendingBackgroundScan = nil

        // A cancelled scan or a topology change made this result obsolete. Keep
        // the existing stale cache visible until the queued follow-up produces
        // current data.
        if !cancelled, pendingRequest == nil || pendingRequest?.spaceIDs == spaceIDs {
            let changed = result != cachedSpacesWithWindows
            cachedSpacesWithWindows = result
            cachedSpacesWithWindowsTime = Date()
            cachedSpacesWithWindowsSpaceIDs = spaceIDs
            cachedSpacesWithWindowsPopulated = true
            if changed {
                invalidateIconCache()
                onIconNeedsUpdate?()
            }
        }

        if let pendingRequest {
            scheduleBackgroundWindowScan(forSpaceIDs: pendingRequest.spaceIDs)
        }
    }

    /// Determines if a space should be shown based on filtering settings
    private func shouldShowSpace(
        _ entry: SpaceEntry,
        nonEmptySpaceIDs: Set<Int>,
        level: IconShrinkLevel
    ) -> Bool {
        if entry.isHidden(in: store.hiddenSpaces) {
            return false
        }
        // A shrunk icon gives up fullscreen Spaces first: their slot carries an
        // app icon or a letter rather than a number, so it is the widest thing
        // a numbers-only rendering can drop
        if !level.showsFullscreenSpaces, entry.label == Labels.fullscreen {
            return false
        }
        // Hide full-screen applications if enabled
        if store.hideFullscreenApps, entry.label == Labels.fullscreen {
            return false
        }
        // Hide empty spaces if enabled
        if store.hideEmptySpaces, !nonEmptySpaceIDs.contains(entry.id) {
            return false
        }
        return true
    }

    /// Resolves visible Spaces on one display, defaulting to the focused display.
    private func resolveDisplaySlots(
        on display: DisplaySpaceInfo? = nil,
        includeHidden: Bool = false,
        level: IconShrinkLevel = .full
    ) -> [ResolvedSlot] {
        let displayID = display?.displayID ?? appState.currentDisplayID ?? ""
        let globalStartIndex = display?.globalStartIndex ?? appState.allDisplaysSpaceInfo
            .first { $0.displayID == displayID }?.globalStartIndex ?? 1
        let entries = display?.entries ?? appState.allSpaceEntries
        let activeSpaceID = display?.activeSpaceID ?? appState.currentSpaceID

        let nonEmptySpaceIDs: Set<Int> = if !includeHidden, store.hideEmptySpaces {
            getCachedSpacesWithWindows(forSpaceIDs: entries.map(\.id))
        } else {
            []
        }

        let labels = fetchLabels(displayID: displayID)
        var slots: [ResolvedSlot] = []

        for (arrayIndex, entry) in entries.enumerated() {
            let localIndex = arrayIndex + 1
            let isActive = entry.id == activeSpaceID
            let isFullscreen = entry.label == Labels.fullscreen

            if !includeHidden, !isActive,
               !shouldShowSpace(entry, nonEmptySpaceIDs: nonEmptySpaceIDs, level: level)
            {
                continue
            }

            let globalIndex = Self.globalIndex(entry: entry, globalStartIndex: globalStartIndex)
            let displayNumber = store.localSpaceNumbers ? (entry.regularIndex ?? localIndex) : globalIndex
            let displayLabel = displayLabel(
                entry: entry,
                displayNumber: displayNumber,
                localIndex: localIndex,
                labels: labels,
                isFullscreen: isFullscreen,
                level: level
            )

            slots.append(ResolvedSlot(
                displayID: displayID,
                localIndex: localIndex,
                globalIndex: globalIndex,
                displayNumber: displayNumber,
                displayLabel: displayLabel,
                spaceID: entry.id,
                isActive: isActive,
                isFullscreen: isFullscreen
            ))
        }

        return slots
    }

    /// Resolves visible spaces across all displays into fully computed slots grouped by display.
    /// Each display contributes only its active Space unless Show all Spaces
    /// is also enabled, in which case every display contributes all of its Spaces.
    private func resolveCrossDisplaySlots(
        _ selection: MenuBarDisplaySelection,
        level: IconShrinkLevel
    ) -> [[ResolvedSlot]] {
        let allSpaceIDsAcrossDisplays = appState.allDisplaysSpaceInfo.flatMap { $0.entries.map(\.id) }
        let nonEmptySpaceIDs: Set<Int> = if !selection.isFallback, store.hideEmptySpaces {
            getCachedSpacesWithWindows(forSpaceIDs: allSpaceIDsAcrossDisplays)
        } else {
            []
        }

        var slotsPerDisplay: [[ResolvedSlot]] = []

        for displayInfo in selection.displays {
            let labels = fetchLabels(displayID: displayInfo.displayID)
            var displaySlots: [ResolvedSlot] = []
            let isCurrentDisplay = displayInfo.displayID == appState.currentDisplayID
            let activeSpaceID = displayInfo.activeSpaceID ?? (isCurrentDisplay ? appState.currentSpaceID : nil)

            for (arrayIndex, entry) in displayInfo.entries.enumerated() {
                // Shrinking past `compact` leaves each display showing only the
                // Space it is on, the same shape as single-icon mode but with
                // every display still represented
                if selection.isFallback || !showAllSpaces || !level.showsInactiveSpaces, entry.id != activeSpaceID {
                    continue
                }

                let localIndex = arrayIndex + 1
                let globalIndex = Self.globalIndex(entry: entry, globalStartIndex: displayInfo.globalStartIndex)
                let isDisplayActiveSpace = entry.id == activeSpaceID
                let isActive = selection.isFallback || entry.id == appState.currentSpaceID
                let isFullscreen = entry.label == Labels.fullscreen

                // Each display keeps its active Space whatever the level, so a
                // display is never left without a slot
                guard isDisplayActiveSpace
                    || shouldShowSpace(entry, nonEmptySpaceIDs: nonEmptySpaceIDs, level: level)
                else {
                    continue
                }

                let displayNumber = store.localSpaceNumbers ? (entry.regularIndex ?? localIndex) : globalIndex
                let displayLabel = displayLabel(
                    entry: entry,
                    displayNumber: displayNumber,
                    localIndex: localIndex,
                    labels: labels,
                    isFullscreen: isFullscreen,
                    level: level
                )

                displaySlots.append(ResolvedSlot(
                    displayID: displayInfo.displayID,
                    localIndex: localIndex,
                    globalIndex: globalIndex,
                    displayNumber: displayNumber,
                    displayLabel: displayLabel,
                    spaceID: entry.id,
                    isActive: isActive,
                    isFullscreen: isFullscreen
                ))
            }

            if !displaySlots.isEmpty {
                slotsPerDisplay.append(displaySlots)
            }
        }

        return slotsPerDisplay
    }

    // MARK: - Slot Helpers

    static func globalIndex(entry: SpaceEntry, globalStartIndex: Int) -> Int {
        let localRegularIndex = entry.regularIndex ?? 0
        return globalStartIndex + max(localRegularIndex - 1, 0)
    }

    /// The number a Space created at 1-based list position `position` would
    /// take on `display`. Mission Control appends new desktops after the
    /// existing ones, so a placeholder extrapolates past the display's last
    /// regular Space - offset by `globalStartIndex` in global numbering.
    static func placeholderNumber(atPosition position: Int, on display: DisplaySpaceInfo, localNumbers: Bool) -> Int {
        let regularPosition = display.regularSpaceCount + position - display.entries.count
        return localNumbers ? regularPosition : display.globalStartIndex + regularPosition - 1
    }

    /// Fetches all custom labels for a display in a single read, following
    /// the scope cascade: the display's overrides win over shared labels,
    /// and a space with no label at either scope inherits the template's
    /// (stored under space 0 in the shared map). A stored empty string -
    /// the explicit "no label" sentinel - drops out at any scope.
    private func fetchLabels(displayID: String) -> [Int: String] {
        var labels = store.spaceLabels.merging(
            store.displaySpaceLabels[displayID] ?? [:]
        ) { _, override in override }
        let template = store.spaceLabels[SpacePreferences.defaultStyleSpace]
        for space in 1 ... Layout.maxSpacesPerDisplay where labels[space] == nil {
            labels[space] = template
        }
        return labels.filter { !$0.value.isEmpty }
    }

    private static func shortened(_ label: String, to limit: Int) -> String {
        guard label.count > limit else {
            return label
        }
        return label.prefix(limit).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Resolves the `#` badge token to the current space number.
    private static func resolveBadge(_ badge: SpaceBadge, space: Int) -> SpaceBadge {
        guard badge.character == BadgeTemplate.spaceToken else {
            return badge
        }
        return SpaceBadge(character: String(space), position: badge.position)
    }

    /// Maps a stored label style to the rendering style used by SpaceIconGenerator.
    /// Multi-character labels use Slim/SlimOutline for auto-expanding width.
    static func renderStyle(for labelStyle: IconStyle, labelLength: Int) -> IconStyle {
        guard labelLength > 1 else {
            return labelStyle
        }
        return switch labelStyle {
        case .square:
            .slim
        case .squareOutline:
            .slimOutline
        case .pill:
            .pill
        case .pillOutline:
            .pillOutline
        default:
            labelStyle
        }
    }

    private func displayLabel(
        entry: SpaceEntry,
        displayNumber: Int,
        localIndex: Int,
        labels: [Int: String],
        isFullscreen: Bool,
        level: IconShrinkLevel = .full
    ) -> String {
        if isFullscreen {
            return entry.label
        }
        if level.usesCustomStyling, let label = labels[localIndex], !label.isEmpty {
            return LabelTemplate.resolve(label, space: displayNumber)
        }
        return store.localSpaceNumbers ? entry.label : String(displayNumber)
    }
}
