import Foundation
import Observation

// MARK: - SettingsPaneID

/// A settings pane addressable from a `whichspace://settings/<pane>` URL.
///
/// Raw values are lowercase because URL matching lowercases before lookup.
enum SettingsPaneID: String, CaseIterable {
    case general
    case spaces
    case mouse
    case keyboard
    case menuBar = "menubar"
    case extras

    /// Resolves a URL pane name, accepting retired names from links already
    /// published: "switching" predates the Mouse rename.
    static func named(_ raw: String) -> Self? {
        if raw == "switching" {
            return .mouse
        }
        return Self(rawValue: raw)
    }

    /// Whether the toolbar offers the pane on this system.
    var isAvailable: Bool {
        self != .extras || ExtrasPane.isAvailable
    }

    /// The macOS version the pane needs, when later than the app's own minimum.
    var minimumMacOS: Int? {
        self == .extras ? MissionControlLabels.minimumMacOS : nil
    }

    /// The SF Symbol above the pane's name in the toolbar.
    var symbolName: String {
        switch self {
        case .general:
            "gearshape"
        case .menuBar:
            "menubar.rectangle"
        case .spaces:
            "square.grid.2x2"
        case .mouse:
            "computermouse"
        case .keyboard:
            "keyboard"
        case .extras:
            "sparkles"
        }
    }

    /// The pane's toolbar title, for naming where a searched setting lives.
    var localizedName: String {
        switch self {
        case .general:
            Localization.paneGeneral
        case .spaces:
            Localization.paneSpaces
        case .mouse:
            Localization.paneMouse
        case .keyboard:
            Localization.paneKeyboard
        case .menuBar:
            Localization.paneMenuBar
        case .extras:
            Localization.paneExtras
        }
    }
}

// MARK: - SettingsAnchor

/// A single setting addressable from a `whichspace://settings` URL, so a link
/// can point at one row rather than a whole pane.
///
/// Raw values are the public vocabulary for those links. Case names can be
/// renamed freely, but changing a raw value breaks links already published.
enum SettingsAnchor: String, CaseIterable {
    case launchAtLogin = "launch-at-login"
    case autoCheckUpdates = "auto-check-updates"
    case autoInstallUpdates = "auto-install-updates"
    case nightlyUpdates = "nightly-updates"
    case checkForUpdates = "check-for-updates"
    case backup
    case diagnostics
    case resetSettings = "reset-settings"

    case iconSize = "icon-size"
    case iconPadding = "icon-padding"
    case shrinkToFit = "shrink-to-fit"
    /// Retired toggle; kept because raw values are published, redirecting
    /// to the Displays picker that replaced it.
    case uniqueIconsPerDisplay = "unique-icons-per-display"
    case displays
    case localSpaceNumbers = "local-space-numbers"
    case displayOrder = "display-order"
    case preserveSystemSpaceNumbers = "preserve-system-space-numbers"
    case separatorColor = "separator-color"
    case separatorStyle = "separator-style"
    case showAllDisplays = "show-all-displays"
    case showAllSpaces = "show-all-spaces"
    case dimInactiveSpaces = "dim-inactive-spaces"
    case hideEmptySpaces = "hide-empty-spaces"
    case minimumSpacesPerDisplay = "hide-single-space"
    case countFullscreenApps = "count-fullscreen-apps"
    case keepOneIconVisible = "keep-one-icon-visible"
    case hideFullscreenApps = "hide-fullscreen-apps"
    case fullscreenLetter = "fullscreen-letter"
    case spacePickerEmptyIndicator = "space-picker-empty-indicator"
    case spacePickerIcons = "space-picker-icons"
    case spacePickerStyle = "space-picker-style"

    case preview
    case spaceLabel = "space-label"
    case numberStyle = "number-style"
    case symbol
    case emoji
    case symbolPosition = "symbol-position"
    case symbolWrap = "symbol-wrap"
    case symbolGap = "symbol-gap"
    case skinTone = "skin-tone"
    case symbolColor = "symbol-color"
    case symbolBackground = "symbol-background"
    case foregroundColor = "foreground-color"
    case backgroundColor = "background-color"
    case invertColors = "invert-colors"
    case badge
    case badgePosition = "badge-position"
    case font
    case sound
    case customSounds = "custom-sounds"

    case accessibility
    case behavior
    case classicSwitching = "classic-switching"
    case click
    /// Retired toggle; kept because raw values are published, redirecting
    /// to the Left-click picker that replaced it.
    case clickToSwitch = "click-to-switch"
    case confirmCloseSpace = "confirm-close-space"
    case horizontalScroll = "horizontal-scroll"
    case instantSwipes = "instant-swipes"
    case invertHorizontalScroll = "invert-horizontal-scroll"
    case invertVerticalScroll = "invert-vertical-scroll"
    case leftClick = "left-click"
    case middleClick = "middle-click"
    case rightClick = "right-click"
    case scroll
    case scrollHaptics = "scroll-haptics"
    case scrollSensitivity = "scroll-sensitivity"
    case scrollWrapAround = "scroll-wrap-around"
    case verticalScroll = "vertical-scroll"

    case hotkeySwitchLeft = "switch-left"
    case hotkeySwitchRight = "switch-right"
    case hotkeySkipEmptySpaces = "skip-empty-spaces"
    case hotkeySwitchPrevious = "switch-previous"
    case hotkeySendLeft = "send-left"
    case hotkeySendRight = "send-right"
    case hotkeySendSkipEmptySpaces = "send-skip-empty-spaces"
    case hotkeyMoveLeft = "move-left"
    case hotkeyMoveRight = "move-right"
    case hotkeyMoveSkipEmptySpaces = "move-skip-empty-spaces"
    case numberedSpaces = "numbered-spaces"

    case missionControlLabels = "mission-control-labels"

    /// The anchor owning the row or section a link lands on. Emoji shares the
    /// Glyph section with symbol, so both point at the same place; keeping the
    /// section's own anchor fixed stops its identity churning as the catalog
    /// picker flips.
    var target: Self {
        switch self {
        case .emoji:
            .symbol
        case .uniqueIconsPerDisplay:
            .displays
        case .clickToSwitch:
            .leftClick
        default:
            self
        }
    }

    /// The pane the row lives on, letting a link name the setting alone.
    var pane: SettingsPaneID {
        switch self {
        case .launchAtLogin, .autoCheckUpdates, .autoInstallUpdates, .nightlyUpdates,
             .checkForUpdates,
             .backup, .diagnostics, .resetSettings:
            .general
        case .iconSize, .iconPadding, .shrinkToFit, .localSpaceNumbers, .displayOrder,
             .preserveSystemSpaceNumbers, .separatorColor,
             .separatorStyle, .showAllDisplays, .showAllSpaces, .dimInactiveSpaces,
             .hideEmptySpaces, .minimumSpacesPerDisplay, .hideFullscreenApps, .fullscreenLetter,
             .countFullscreenApps, .keepOneIconVisible, .spacePickerEmptyIndicator, .spacePickerIcons,
             .spacePickerStyle:
            .menuBar
        case .preview, .uniqueIconsPerDisplay, .displays, .spaceLabel, .numberStyle, .symbol,
             .emoji, .symbolPosition, .symbolWrap, .symbolGap, .skinTone, .symbolColor,
             .symbolBackground, .foregroundColor, .backgroundColor, .invertColors, .badge,
             .badgePosition, .font, .sound, .customSounds:
            .spaces
        case .accessibility, .behavior, .classicSwitching, .click, .clickToSwitch, .confirmCloseSpace,
             .horizontalScroll, .instantSwipes, .invertHorizontalScroll, .invertVerticalScroll, .leftClick,
             .middleClick, .rightClick, .scroll, .scrollHaptics, .scrollSensitivity, .scrollWrapAround,
             .verticalScroll:
            .mouse
        case .hotkeySwitchLeft, .hotkeySwitchRight, .hotkeySkipEmptySpaces, .hotkeySwitchPrevious,
             .hotkeySendLeft, .hotkeySendRight, .hotkeySendSkipEmptySpaces,
             .hotkeyMoveLeft, .hotkeyMoveRight, .hotkeyMoveSkipEmptySpaces, .numberedSpaces:
            .keyboard
        case .missionControlLabels:
            .extras
        }
    }
}

// MARK: - SettingRequirement

/// What a linked setting needs, as `macos=27&version=1.7.0` in the link. It
/// lets a copy too old to know the setting say what would make it appear.
struct SettingRequirement: Equatable {
    var macOS: Int?
    var version: String?

    /// Why the setting cannot be shown on this system.
    ///
    /// A nightly is numbered after the release it builds on, so 1.6.0-nightly.950
    /// may hold what ships in 1.7.0. A newer nightly could be all it takes, so
    /// no version is named to anyone running one, or a development build.
    func unmet(macOS currentMacOS: Int, version currentVersion: String) -> UnavailableSetting {
        if let macOS, macOS > currentMacOS {
            return .needsMacOS(macOS)
        }
        if let version, !AppInfo.isNightlyOrDevelopment(currentVersion),
           currentVersion.compare(version, options: .numeric) == .orderedAscending
        {
            return .needsVersion(version)
        }
        return .unknown
    }
}

/// Where a settings link leads on this system, and what to explain there.
struct SettingsDestination: Equatable {
    let pane: SettingsPaneID?
    let focus: SettingsFocus?
    let problem: UnavailableSetting?

    /// - Parameter requirement: What the link says the setting needs, when
    ///   this version does not know the setting.
    init(
        pane: SettingsPaneID?,
        focus: SettingsFocus? = nil,
        missing requirement: SettingRequirement? = nil,
        macOS: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        version: String = AppInfo.version
    ) {
        // What this version knows about its own pane beats what the link says
        if let minimum = pane?.minimumMacOS, minimum > macOS {
            self.pane = nil
            self.focus = nil
            problem = .needsMacOS(minimum)
        } else {
            self.pane = pane
            self.focus = focus
            problem = requirement?.unmet(macOS: macOS, version: version)
        }
    }
}

/// Why a settings link leads nowhere.
enum UnavailableSetting: Equatable {
    case needsMacOS(Int)
    case needsVersion(String)
    /// Most likely added in a later version, but the link does not say which
    case unknown
}

// MARK: - SettingsFocus

/// What a deep link asks the window to do with the setting it names.
///
/// Both forms select the pane and scroll the row into view; only `highlight`
/// lights it up, so a link can land on a setting without the flash of
/// emphasis.
enum SettingsFocus: Equatable {
    case highlight(SettingsAnchor)
    case navigate(SettingsAnchor)

    /// The row the link points at, whichever form it took.
    var anchor: SettingsAnchor {
        switch self {
        case let .highlight(anchor), let .navigate(anchor):
            anchor
        }
    }

    /// Whether the row lights up once it is in view.
    var isEmphasized: Bool {
        switch self {
        case .highlight:
            true
        case .navigate:
            false
        }
    }
}

// MARK: - SettingsHighlighter

/// Tracks the row a deep link pointed at, and whether it asked for emphasis.
///
/// The focus clears itself after a few seconds so a highlight reads as a
/// pointer to a setting rather than a state the row is stuck in.
@MainActor
@Observable
final class SettingsHighlighter {
    /// How long a highlight stays lit - pulses and hold - before it fades
    static let duration: Duration = .seconds(2.5)

    private(set) var focus: SettingsFocus?

    /// Bumped for every link pointed, so one landing on an already-lit row
    /// still replays its pulse.
    private(set) var pointCount = 0

    /// The row a link pointed at, whether or not it lights up.
    var anchor: SettingsAnchor? {
        focus?.anchor
    }

    @ObservationIgnored private var clearTask: Task<Void, Never>?

    /// Whether the given row is the one a link asked to light up. Rows carry
    /// their own anchor, so they ask rather than compare.
    func isEmphasizing(_ anchor: SettingsAnchor?) -> Bool {
        guard let anchor, let focus, focus.isEmphasized else {
            return false
        }
        return focus.anchor.target == anchor
    }

    /// Points the window at a row, replacing whatever a previous link asked
    /// for. Passing nil clears immediately, which is what a paneless link
    /// wants.
    func point(at focus: SettingsFocus?) {
        clearTask?.cancel()
        self.focus = focus
        guard focus != nil else {
            return
        }
        pointCount += 1
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: Self.duration)
            guard !Task.isCancelled else {
                return
            }
            self?.focus = nil
        }
    }
}
