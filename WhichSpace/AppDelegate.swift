import AppKit
import Defaults
import LaunchAtLogin
import Observation
import os.log
import QuartzCore
import Settings
@preconcurrency import Sparkle

// MARK: - NSEvent Right-Click Detection

/// macOS 27 hosts status items out of process, so their events can lose the
/// button window's coordinates and modifier flags.
private let statusItemEventsArriveOutOfProcess =
    ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

extension NSEvent {
    private var statusItemModifierFlags: ModifierFlags {
        guard statusItemEventsArriveOutOfProcess else {
            return modifierFlags
        }
        return modifierFlags.union(Self.modifierFlags)
    }

    var isRightClick: Bool {
        type == .rightMouseUp || statusItemModifierFlags.contains(.control)
    }

    var isOptionClick: Bool {
        statusItemModifierFlags.contains(.option)
    }

    var isControlClick: Bool {
        statusItemModifierFlags.contains(.control)
    }

    @MainActor
    func statusItemLocation(in window: NSWindow?) -> CGPoint {
        guard statusItemEventsArriveOutOfProcess, let window else {
            return locationInWindow
        }
        return window.convertPoint(fromScreen: Self.mouseLocation)
    }
}

// MARK: - Updater Settings

/// Sparkle exposes both preferences under the seam's names.
extension SPUUpdater: UpdaterSettingsProvider {}

// MARK: - Launch at Login Protocol

/// Protocol for abstracting LaunchAtLogin for testability
protocol LaunchAtLoginProvider {
    var isEnabled: Bool { get set }
}

/// Default implementation using the actual LaunchAtLogin library
struct DefaultLaunchAtLoginProvider: LaunchAtLoginProvider {
    var isEnabled: Bool {
        get { LaunchAtLogin.isEnabled }
        set { LaunchAtLogin.isEnabled = newValue }
    }
}

// MARK: - Confirmation Alert

/// Closure that shows a confirmation alert and returns whether the user confirmed.
typealias ConfirmAction = (
    _ message: String, _ detail: String, _ confirmTitle: String, _ isDestructive: Bool
) -> Bool

// MARK: - Click Permission

/// Whether a left click may switch Spaces, or has to ask for permission first.
enum ClickPermission {
    /// The user turned click-to-switch off, so the click does nothing
    case disabled
    /// The click's prompt turned click-to-switch on. The click ends there,
    /// since the menu bar may have changed while the prompt was up, and the
    /// next click switches.
    case enabled
    case granted
    case needsRequest
    /// Permission was revoked while the app runs; the frozen trust flag
    /// still reads trusted but the live capability is gone
    case revoked
}

// MARK: - App Delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, SPUUpdaterDelegate,
    SPUStandardUserDriverDelegate
{
    // MARK: - Properties

    private let confirmAction: ConfirmAction
    /// Asks whether a left click should switch Spaces and returns the
    /// answer. Injected so tests never open the alert.
    private let clickToSwitchPrompt: @MainActor () -> Bool
    private let appState: AppState
    private let missionControlNotificationSender: (CFString) -> Void
    private(set) var actionHandler: ActionHandler!
    private var interactionMonitor: Any?
    private var globalInteractionMonitor: Any?
    private var missionControlLabels: MissionControlLabels?
    private var scrollMonitor: Any?
    private var globalScrollMonitor: Any?
    var statusBarItem: NSStatusItem!
    private var spaceHover: SpaceHover?
    /// Hit testing renders every slot, so the layout is kept for as long as
    /// the icon it describes
    private var hoverLayout: (icon: NSImage, layout: StatusBarLayout)?
    private var spaceReorder: SpaceReorder?
    private var trackpadSwipes: TrackpadSwipeTap?
    private var spaceReorderPermissionTask: Task<Void, Never>?
    private var toolTipRestore: Task<Void, Never>?
    private var menuBarAppearanceObservation: NSKeyValueObservation?
    private weak var menuBarAppearanceWindow: NSWindow?

    /// Switches one Space left or right, past the skipped ones; injectable so
    /// scroll tests don't move real Spaces
    private let relativeSpaceSwitchAction: (_ goRight: Bool, _ wrap: Bool, _ skipping: Set<Int>) -> Bool
    /// Closes the Space with the given ID; injectable so middle-click tests
    /// never drive Mission Control
    private let closeSpaceAction: @MainActor (Int) -> Void
    /// Reports whether a Space can close, for the status menu item
    private let canCloseSpace: @MainActor (Int) -> Bool
    /// Plays scroll haptics; injectable so gesture classification can be tested.
    private let scrollHapticAction: @MainActor (Int) -> Void
    /// Reports Accessibility trust; injectable so click tests don't depend on the host's TCC state
    private let isProcessTrusted: () -> Bool
    /// Reports the live capability reading; injectable for the same reason
    private let isCapabilityTrusted: () -> Bool

    /// Clears recorded hotkeys on a full settings reset; a no-op in tests
    private let resetHotkeysAction: () -> Void

    /// Restores Sparkle's update settings on a full settings reset. Nil falls
    /// back to the live updater, which tests never create; injecting a spy
    /// keeps them off Sparkle's real defaults.
    private let resetUpdaterSettingsAction: (() -> Void)?

    /// Records why a click produced no switch; the early returns below leave
    /// no other trace.
    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "Click")
    /// Accumulated precise scroll delta at 100% sensitivity; a switch fires on crossing
    private static let scrollSpaceBaseThreshold = 50.0
    /// Minimum interval between scroll-triggered switches, so a flick lands one Space over
    private static let scrollSwitchCooldown: TimeInterval = 0.3
    private var scrollAccumulator = 0.0
    private var lastScrollSwitchTimestamp: TimeInterval = -.infinity
    /// Whether a scroll has already deep-linked System Settings after a revoke
    private var scrollOpenedSettingsForRevocation = false
    /// Reads whether anyone else's status items are still drawn
    private let menuBarVisibilityProbe: MenuBarVisibilityProbe
    private var evictionDetector = MenuBarEvictionDetector()
    private(set) var pendingEvictionCheck: Task<Void, Never>?
    private var neighbourWidthTask: Task<Void, Never>?
    private var evictionObservationTasks: [Task<Void, Never>] = []
    /// The display the status item was last seen drawn on. `NSWindow.screen`
    /// can go nil once the window is hidden, which is exactly when the display
    /// needs naming, so the last good answer is kept.
    private var lastKnownStatusDisplay: CGRect?
    /// Whether the screen is showing the desktop rather than the lock screen,
    /// the screensaver, or a sleeping display.
    private var sessionIsActive = true

    private var launchAtLogin: LaunchAtLoginProvider
    private var preferenceObservationTasks: [Task<Void, Never>] = []
    private var settingsCoordinator: SettingsWindowCoordinator?
    private var updaterController: SPUStandardUpdaterController!
    private var isExplainingUnavailableSetting = false
    /// Where the latest settings link points, until Settings can open there
    private(set) var pendingSettingsDestination: SettingsDestination?
    private var isProbingChannel = false
    private var channelProbeFoundUpdate = false
    /// Reruns the channel probe when the current session ends
    private var channelProbePending = false
    /// Between Sparkle's show-update and finish-session callbacks
    private var isShowingUpdate = false
    /// Whether a newer version is known to exist, for the Settings button
    private(set) lazy var updateStatus = UpdateStatus(store: store)
    private var hotkeyCenter: HotkeyCenter?

    private(set) var observationTask: Task<Void, Never>?
    private(set) var statusBarIconUpdateCount = 0
    /// The icon last installed, with where its Spaces are
    private var installedIcon: (icon: NSImage, layout: StatusBarLayout)?
    private var transition: SpaceTransition?
    /// When the icons stop moving. Until then a click could land on a Space
    /// other than the one under the pointer. Set directly by tests.
    var spacesSettle: TimeInterval = 0
    /// The mouse buttons that went down before the icons last stopped moving,
    /// numbered as in `NSEvent.pressedMouseButtons`
    private var stalePresses = 0
    private var transitionTask: Task<Void, Never>?
    private(set) var statusMenu: NSMenu!
    private(set) var statusMenuLabelField = SpaceLabelMenuField()
    /// The status menu items that act on Spaces, each shown only when it
    /// applies to the Space the menu was opened over
    let statusMenuSpaceItems = StatusMenuSpaceItems()

    /// Convenience accessor for the store via appState
    private var store: DefaultsStore {
        appState.store
    }

    // MARK: - Initialization

    /// Default initializer for production use
    override init() {
        let env = AppEnvironment.shared
        appState = env.appState
        let confirm: ConfirmAction = {
            ConfirmationAlert(message: $0, detail: $1, confirmTitle: $2, isDestructive: $3).runModal()
        }
        confirmAction = confirm
        clickToSwitchPrompt = { ClickToSwitchAlert().runModal() }
        launchAtLogin = DefaultLaunchAtLoginProvider()
        missionControlNotificationSender = { notification in
            _ = CoreDockSendNotification(notification)
        }
        relativeSpaceSwitchAction = { goRight, wrap, skipping in
            guard Accessibility.canSwitchSpaces else {
                return false
            }
            return SpaceSwitcher.switchRelative(goRight: goRight, wrap: wrap, skippingSpaceIDs: skipping)
        }
        scrollHapticAction = HapticActuator.actuate
        isProcessTrusted = { Accessibility.canSwitchSpaces }
        isCapabilityTrusted = { Accessibility.liveStatus.capabilityTrusted }
        menuBarVisibilityProbe = CGMenuBarVisibilityProbe()
        resetHotkeysAction = { HotkeyCenter.resetBindings() }
        resetUpdaterSettingsAction = nil
        let spaceCloser = SpaceCloser(
            appState: env.appState,
            displaySpaceProvider: CGSDisplaySpaceProvider(),
            confirmAction: confirm
        ) {
            _ = CoreDockSendNotification("com.apple.expose.awake" as CFString)
        }
        closeSpaceAction = { spaceCloser.close(spaceID: $0) }
        canCloseSpace = { spaceCloser.canClose(spaceID: $0) }
        super.init()
        configureActionHandler()
    }

    /// Testable initializer with dependency injection
    init(
        appState: AppState,
        confirmAction: @escaping ConfirmAction,
        clickToSwitchPrompt: @escaping @MainActor () -> Bool = { ClickToSwitchAlert().runModal() },
        launchAtLogin: LaunchAtLoginProvider = DefaultLaunchAtLoginProvider(),
        missionControlNotificationSender: @escaping (CFString) -> Void = { notification in
            _ = CoreDockSendNotification(notification)
        },
        relativeSpaceSwitchAction: @escaping (
            _ goRight: Bool, _ wrap: Bool, _ skipping: Set<Int>
        ) -> Bool = { goRight, wrap, skipping in
            guard Accessibility.canSwitchSpaces else {
                return false
            }
            return SpaceSwitcher.switchRelative(goRight: goRight, wrap: wrap, skippingSpaceIDs: skipping)
        },
        scrollHapticAction: @escaping @MainActor (Int) -> Void = HapticActuator.actuate,
        isProcessTrusted: @escaping () -> Bool = { Accessibility.canSwitchSpaces },
        isCapabilityTrusted: @escaping () -> Bool = { Accessibility.liveStatus.capabilityTrusted },
        menuBarVisibilityProbe: MenuBarVisibilityProbe = CGMenuBarVisibilityProbe(),
        closeSpaceAction: @escaping @MainActor (Int) -> Void = { _ in },
        canCloseSpace: @escaping @MainActor (Int) -> Bool = { _ in false },
        chooseSettingsFile: @escaping @MainActor (NSSavePanel) -> URL? = ActionHandler.chooseSettingsFile,
        accessibilityPermissionPrompt: @escaping @MainActor () -> Bool = ActionHandler.showAccessibilityPermissionAlert,
        // Defaults to a no-op: the hotkey library stores bindings in the host
        // app's standard defaults domain, so a test resetting through the
        // real action would wipe the developer's recorded hotkeys
        resetHotkeysAction: @escaping () -> Void = {},
        resetUpdaterSettingsAction: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.confirmAction = confirmAction
        self.clickToSwitchPrompt = clickToSwitchPrompt
        self.launchAtLogin = launchAtLogin
        self.missionControlNotificationSender = missionControlNotificationSender
        self.relativeSpaceSwitchAction = relativeSpaceSwitchAction
        self.scrollHapticAction = scrollHapticAction
        self.isProcessTrusted = isProcessTrusted
        self.isCapabilityTrusted = isCapabilityTrusted
        self.menuBarVisibilityProbe = menuBarVisibilityProbe
        self.closeSpaceAction = closeSpaceAction
        self.canCloseSpace = canCloseSpace
        self.resetHotkeysAction = resetHotkeysAction
        self.resetUpdaterSettingsAction = resetUpdaterSettingsAction
        super.init()
        configureActionHandler(
            chooseSettingsFile: chooseSettingsFile,
            accessibilityPermissionPrompt: accessibilityPermissionPrompt
        )
    }

    private func configureActionHandler(
        chooseSettingsFile: @escaping @MainActor (NSSavePanel) -> URL? = ActionHandler.chooseSettingsFile,
        accessibilityPermissionPrompt: @escaping @MainActor () -> Bool = ActionHandler.showAccessibilityPermissionAlert
    ) {
        actionHandler = ActionHandler(
            appState: appState,
            launchAtLogin: launchAtLogin,
            confirmAction: confirmAction,
            chooseFile: chooseSettingsFile,
            accessibilityPermissionPrompt: accessibilityPermissionPrompt,
            onStatusBarIconNeedsUpdate: { [weak self] in
                self?.updateStatusBarIcon()
            },
            onCheckForUpdates: { [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                self?.updaterController.checkForUpdates(nil)
            },
            onOpenSettings: { [weak self] in
                self?.showSettingsWindow()
            },
            onResetHotkeys: { [weak self] in
                self?.resetHotkeysAction()
            },
            onResetUpdaterSettings: { [weak self] in
                self?.resetUpdaterSettings()
            }
        )
    }

    /// Returns Sparkle's update settings to their shipped values. The updater
    /// persists them in its own SU* defaults, outside the store's key list,
    /// so `DefaultsStore.resetAll()` cannot reach them.
    private func resetUpdaterSettings() {
        if let resetUpdaterSettingsAction {
            resetUpdaterSettingsAction()
            return
        }
        guard let updater = updaterController?.updater else {
            return
        }
        // Shipped defaults: Info.plist enables automatic checks, automatic
        // installs are off
        updater.automaticallyChecksForUpdates = true
        updater.automaticallyDownloadsUpdates = false
    }

    // MARK: - Settings Window

    /// Opens (creating on first use) the settings window, optionally on a
    /// named pane with one row scrolled into view.
    func showSettingsWindow(pane: SettingsPaneID? = nil, focus: SettingsFocus? = nil) {
        if settingsCoordinator == nil {
            SettingsToolbarWidth.updatePaneContentWidth()
            let onClassicSwitchingDisabled: () -> Void = { [weak self] in
                self?.showSpaceSwipeGestureGuidanceIfNeeded()
            }
            let model = SettingsModel(
                store: store,
                launchAtLogin: launchAtLogin,
                onClassicSwitchingDisabled: onClassicSwitchingDisabled
            )
            let editorModel = SpaceEditorModel(appState: appState, confirmAction: confirmAction)
            let highlighter = SettingsHighlighter()
            let generalPane = Settings.PaneHostingController(pane: Settings.Pane(
                identifier: .general,
                title: Localization.paneGeneral,
                toolbarIcon: NSImage(
                    systemSymbolName: SettingsPaneID.general.symbolName,
                    accessibilityDescription: nil
                )!
            ) {
                GeneralPane(
                    model: model,
                    updater: updaterController?.updater,
                    updateStatus: updateStatus,
                    onCheckForUpdates: { [weak self] in self?.actionHandler.checkForUpdates() },
                    onUpdateChannelChanged: { [weak self] in self?.probeUpdateChannel() },
                    onImportSettings: { [weak self] in self?.actionHandler.importSettings() },
                    onExportSettings: { [weak self] in self?.actionHandler.exportSettings() },
                    onCopyDiagnostics: { [weak self] in self?.actionHandler.copyDiagnostics() ?? false },
                    onResetAllSettings: { [weak self] in self?.actionHandler.resetAllSettings() }
                )
                .environment(highlighter)
            })
            let spacesPane = Settings.PaneHostingController(pane: Settings.Pane(
                identifier: .spaces,
                title: Localization.paneSpaces,
                toolbarIcon: NSImage(systemSymbolName: SettingsPaneID.spaces.symbolName, accessibilityDescription: nil)!
            ) {
                SpacesPane(model: editorModel) { [weak self] in
                    self?.actionHandler.openCustomSoundsFolder()
                }
                .environment(highlighter)
            })
            let menuBarPane = Settings.PaneHostingController(pane: Settings.Pane(
                identifier: .menuBar,
                title: Localization.paneMenuBar,
                toolbarIcon: NSImage(
                    systemSymbolName: SettingsPaneID.menuBar.symbolName,
                    accessibilityDescription: nil
                )!
            ) {
                MenuBarPane(model: model)
                    .environment(highlighter)
            })
            let mousePane = Settings.PaneHostingController(pane: Settings.Pane(
                identifier: .mouse,
                title: Localization.paneMouse,
                toolbarIcon: NSImage(systemSymbolName: SettingsPaneID.mouse.symbolName, accessibilityDescription: nil)!
            ) {
                MousePane(model: model) { [weak self] intensity in
                    self?.scrollHapticAction(intensity)
                }
                .environment(highlighter)
            })
            let keyboardPane = Settings.PaneHostingController(pane: Settings.Pane(
                identifier: .keyboard,
                title: Localization.paneKeyboard,
                toolbarIcon: NSImage(
                    systemSymbolName: SettingsPaneID.keyboard.symbolName,
                    accessibilityDescription: nil
                )!
            ) {
                KeyboardPane(model: model, editorModel: editorModel, appState: appState) { [weak self] in
                    self?.showSettingsWindow(pane: .mouse, focus: .highlight(.behavior))
                }
                .environment(highlighter)
            })
            var panes: [SettingsPane] = [generalPane, menuBarPane, spacesPane, mousePane, keyboardPane]
            if ExtrasPane.isAvailable {
                panes.append(Settings.PaneHostingController(pane: Settings.Pane(
                    identifier: .extras,
                    title: Localization.paneExtras,
                    toolbarIcon: NSImage(
                        systemSymbolName: SettingsPaneID.extras.symbolName,
                        accessibilityDescription: nil
                    )!
                ) {
                    ExtrasPane(model: model)
                        .environment(highlighter)
                }))
            }
            settingsCoordinator = SettingsWindowCoordinator(
                models: [model, editorModel],
                panes: panes,
                highlighter: highlighter
            ) { [weak self] in
                self?.restoreAccessoryPolicyIfIdle()
            }
        }
        settingsCoordinator?.show(pane: pane, focus: focus)
    }

    // MARK: - NSApplicationDelegate

    func applicationWillTerminate(_: Notification) {
        toolTipRestore?.cancel()
        spaceHover?.stop()
        spaceReorder?.stop()
        trackpadSwipes?.stop()
        DockWindowDrag.shared?.end()
        SpaceSwitcher.restoreForwardedHotKeys()
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Skip full app setup when running as a test host
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }

        // macOS 27 marks the accessory process eligible for automatic
        // termination during launch window restoration and can silently
        // reap it, killing the status item with it. Opt out both here and
        // in Info.plist (NSSupportsAutomaticTermination)
        ProcessInfo.processInfo.disableAutomaticTermination(
            "menu bar app must stay resident"
        )

        // AppKit's tooltip manager reads this key
        // register() keeps it session-only and yields to a user-set value
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 500])

        // Offer to move to /Applications when launched from elsewhere (e.g. Downloads)
        // - running translocated would break Sparkle updates.
        // A debug build lives in DerivedData, which is never an Applications
        // folder, so it would offer to replace the installed copy and trash
        // the build product out from under the running process.
        #if !DEBUG
            AppMover.moveIfNecessary(appName: AppInfo.appName)
        #endif

        // Menu bar only - no Dock icon or app-switcher entry
        NSApp.setActivationPolicy(.accessory)

        // Register recorded global hotkeys; inert until the user records one
        hotkeyCenter = HotkeyCenter(appState: appState, store: store)

        // Keep the live capability reading current so the settings banner and
        // switching surfaces notice a mid-session revoke
        Accessibility.startRevocationWatch()

        // Draw Space labels in Mission Control while the setting is on
        missionControlLabels = MissionControlLabels(appState: appState)
        missionControlLabels?.start()

        // Start Sparkle so scheduled update checks run
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        ScriptingHelpers.liveUpdaterSettings = updaterController.updater
        schedulePendingSettings()

        // Create the status item and keep its icon in sync with renderer state
        statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureMenuBarIcon()
        appState.renderer.onIconNeedsUpdate = { [weak self] in
            self?.updateStatusBarIcon()
        }

        // Begin observing app state, Space changes, and preference edits
        startObservingAppState()
        startObservingSpaceChanges()
        startObservingPreferences()
        startObservingSpaceReorderPermission()
        SpaceSwitcher.onInstantSwitchingLost = { [weak self] in
            self?.updateTrackpadSwipes()
        }
        updateTrackpadSwipes()

        // Warm the symbol/emoji catalogs off-main so the first settings-window
        // open doesn't pay for instantiating ~600 NSImages on the main thread
        Task.detached(priority: .utility) {
            _ = ItemData.symbols.count
            _ = ItemData.emojis.count
        }

        // macOS 27 only honors instant dock swipes while its corresponding
        // trackpad gesture is enabled. Defer the modal until launch setup has
        // returned, then offer to apply the setting through Apple's backend.
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.showSpaceSwipeGestureGuidanceIfNeeded()
        }
    }

    func showSpaceSwipeGestureGuidanceIfNeeded() {
        let requiresSetting = SpaceSwitcher.requiresSpaceSwipeGestureSetting
        guard requiresSetting, Self.shouldShowSpaceSwipeGestureGuidance(
            requiresSetting: requiresSetting,
            usesClassicSwitching: store.classicSpaceSwitching,
            gestureEnabled: SpaceSwitcher.spaceSwipeGestureSettingEnabled
        ) else {
            return
        }

        switch SpaceSwipeGestureAlert().runModal() {
        case .enableInstantSwitching:
            if !SpaceSwitcher.enableSpaceSwipeGestureSetting(),
               let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")
            {
                NSWorkspace.shared.open(url)
            }
        case .useClassicSwitching:
            store.classicSpaceSwitching = true
        }
    }

    static func shouldShowSpaceSwipeGestureGuidance(
        requiresSetting: Bool,
        usesClassicSwitching: Bool,
        gestureEnabled: Bool
    ) -> Bool {
        requiresSetting && !usesClassicSwitching && !gestureEnabled
    }

    /// Shows Settings when the app is opened while already running.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if !isShowingUpdate {
            let isSettingsVisible = settingsCoordinator?.isWindowVisible == true
            showSettingsWindow(pane: isSettingsVisible ? nil : .general)
        }
        // Prevent macOS/SwiftUI from opening its own windows
        return false
    }

    func application(_: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = URLCommand.parse(url) else {
                NSLog("AppDelegate: ignoring unrecognized URL '%@'", url.absoluteString)
                continue
            }
            handleURLCommand(command)
        }
    }

    /// Routes a parsed `whichspace://` command through the same helpers as the
    /// AppleScript and Shortcuts surfaces, so validation and reset semantics match.
    private func handleURLCommand(_ command: URLCommand) {
        do {
            switch command {
            case let .switchToSpace(number, label, badge):
                try ScriptingHelpers.switchToSpace(number: number, appState: appState)
                // Keyed by the target Space number, so these cannot race the
                // asynchronous switch animation
                if let label {
                    ScriptingHelpers.setLabel(label, forSpace: number, appState: appState, store: store)
                }
                if let badge {
                    try ScriptingHelpers.setBadge(badge, forSpace: number, appState: appState, store: store)
                }
            case .switchLeft:
                try ScriptingHelpers.switchRelative(goRight: false, appState: appState)
            case .switchRight:
                try ScriptingHelpers.switchRelative(goRight: true, appState: appState)
            case .switchPrevious:
                try ScriptingHelpers.switchToPreviousSpace(appState: appState)
            case let .importSettings(url):
                actionHandler.importSettings(suggestedURL: url)
            case let .exportSettings(url):
                actionHandler.exportSettings(to: url)
            case .copyDiagnostics:
                ScriptingHelpers.copyDiagnostics(appState: appState, store: store)
            case let .setSpaceAppearance(position, display, patch):
                // A URL has no reply channel, so a bad value is shown rather
                // than silently dropped
                do {
                    let key = try ScriptingHelpers.spaceKey(position: position, display: display, appState: appState)
                    try ScriptingHelpers.applyAppearance(
                        patch, at: key, darkMode: appState.darkModeEnabled, store: store
                    )
                } catch {
                    actionHandler.showAppearanceFailedAlert(detail: error.localizedDescription)
                }
            case let .resetSpace(position, display):
                do {
                    let key = try ScriptingHelpers.spaceKey(position: position, display: display, appState: appState)
                    ScriptingHelpers.resetSpace(at: key, store: store)
                } catch {
                    actionHandler.showAppearanceFailedAlert(detail: error.localizedDescription)
                }
            case let .resetSpaceColors(position, display):
                do {
                    let key = try ScriptingHelpers.spaceKey(position: position, display: display, appState: appState)
                    ScriptingHelpers.resetColors(at: key, store: store)
                } catch {
                    actionHandler.showAppearanceFailedAlert(detail: error.localizedDescription)
                }
            case let .resetSpaceIcon(position, display):
                do {
                    let key = try ScriptingHelpers.spaceKey(position: position, display: display, appState: appState)
                    ScriptingHelpers.resetIcon(at: key, store: store)
                } catch {
                    actionHandler.showAppearanceFailedAlert(detail: error.localizedDescription)
                }
            case let .moveWindowToSpace(number, follow):
                // A URL has no reply channel, so failures are only logged
                Task {
                    do {
                        try await ScriptingHelpers.moveWindow(toSpace: number, follow: follow, appState: appState)
                    } catch {
                        NSLog("AppDelegate: URL command failed - %@", error.localizedDescription)
                    }
                }
            case let .moveWindowRelative(goRight, follow):
                Task {
                    do {
                        try await ScriptingHelpers.moveWindowRelative(
                            goRight: goRight,
                            follow: follow,
                            appState: appState,
                            store: store
                        )
                    } catch {
                        NSLog("AppDelegate: URL command failed - %@", error.localizedDescription)
                    }
                }
            case let .openSettings(pane, focus):
                follow(SettingsDestination(pane: pane, focus: focus))
            case let .unavailableSetting(pane, requirement):
                follow(SettingsDestination(pane: pane, missing: requirement))
            }
        } catch {
            NSLog("AppDelegate: URL command failed - %@", error.localizedDescription)
        }
    }

    /// Opens Settings where a link points, once that is possible. The latest
    /// link wins over any still waiting, and a later turn finds none left.
    private func follow(_ destination: SettingsDestination) {
        pendingSettingsDestination = destination
        schedulePendingSettings()
    }

    /// A link that launches the app arrives before the updater exists, and
    /// Settings built without it would show update toggles that do nothing.
    /// Launching calls this again once the updater is running.
    ///
    /// A run loop block, unlike a main queue one, lets the menu bar icon keep
    /// updating while the alert is up.
    private func schedulePendingSettings() {
        guard updaterController != nil, pendingSettingsDestination != nil, !isExplainingUnavailableSetting else {
            return
        }
        RunLoop.main.perform { [weak self] in
            MainActor.assumeIsolated {
                self?.openPendingSettings()
            }
        }
    }

    private func openPendingSettings() {
        guard let destination = pendingSettingsDestination else {
            return
        }
        pendingSettingsDestination = nil
        showSettingsWindow(pane: destination.pane, focus: destination.focus)
        guard let problem = destination.problem else {
            return
        }
        // Links opened while the alert is up wait for it to close
        isExplainingUnavailableSetting = true
        let wantsUpdate = UnavailableSettingAlert(reason: problem).runModal()
        isExplainingUnavailableSetting = false
        if wantsUpdate {
            actionHandler.checkForUpdates()
        }
        schedulePendingSettings()
    }

    // MARK: - Observation

    /// Test hook to start the observation task. In production, this is called from applicationDidFinishLaunching.
    ///
    /// Uses `withCheckedContinuation` to suspend until `statusBarIcon` changes, avoiding
    /// wasteful polling. The `withObservationTracking` closure fires `onChange` once per
    /// change, so we loop to re-register after each update.
    func startObservingAppState() {
        observationTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else {
                    return
                }
                await withCheckedContinuation { continuation in
                    _ = withObservationTracking {
                        self.appState.statusBarIcon
                    } onChange: {
                        continuation.resume()
                    }
                }
                await MainActor.run {
                    self.updateStatusBarIcon()
                }
            }
        }
    }

    /// Dragging and swiping need event taps, which only work while permission
    /// is granted. Follows a grant or revoke without waiting for a relaunch.
    private func startObservingSpaceReorderPermission() {
        spaceReorderPermissionTask = Task { [weak self] in
            while !Task.isCancelled {
                await withCheckedContinuation { continuation in
                    _ = withObservationTracking {
                        Accessibility.liveStatus.capabilityTrusted
                    } onChange: {
                        continuation.resume()
                    }
                }
                guard let self, !Task.isCancelled else {
                    return
                }
                updateStatusBarIcon()
                updateTrackpadSwipes()
            }
        }
    }

    /// Cancels the observation task. Call this in test teardown to prevent leaks.
    func stopObservingAppState() {
        spaceReorderPermissionTask?.cancel()
        spaceReorderPermissionTask = nil
        spaceReorder?.stop()
        spaceReorder = nil
        trackpadSwipes?.stop()
        trackpadSwipes = nil
        observationTask?.cancel()
        observationTask = nil
        stopObservingIconVisibility()
        stopObservingPreferences()
    }

    func stopObservingPreferences() {
        for task in preferenceObservationTasks {
            task.cancel()
        }
        preferenceObservationTasks.removeAll()
    }

    /// Starts observing space change notifications to play sound
    private func startObservingSpaceChanges() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSpaceDidChange),
            name: .currentDisplaySpaceDidChange,
            object: appState
        )
    }

    @objc private func handleSpaceDidChange() {
        // Per-space override ("" = silent) falls back to the global default sound
        guard let soundName = SpacePreferences.resolvedSoundName(
            forSpace: appState.currentSpace,
            display: appState.currentDisplayID,
            store: store
        ) else {
            return
        }
        // Copy to allow overlapping sounds on rapid switches
        guard let sound = NSSound(named: NSSound.Name(soundName))?.copy() as? NSSound else {
            NSLog("AppDelegate: failed to load sound '%@'", soundName)
            return
        }
        sound.play()
    }

    /// Observes preference changes that affect the status bar icon using Defaults async streams.
    /// Internal so tests can drive the observation streams directly.
    func startObservingPreferences() {
        stopObservingPreferences()

        // Derived from the KeySpecs registry so newly added preferences are
        // observed automatically. The split decides which edits earn the
        // shrink ladder another attempt at full size: one that changes how
        // wide the item draws does, one that only repaints it does not, or
        // every colour edit would widen the item and reflow the whole menu
        // bar.
        //
        // The classification is by key rather than by measuring the rendered
        // width either side of the change. A write through `DefaultsStore`
        // updates both its memo and the mutation counter keying the icon
        // cache before this observer runs, so both readings would be of the
        // width the change already produced.
        observePreferences(store.widthAffectingKeys, resettingShrinkLevel: true)
        updateShrinkObservation()
        observePreferences(store.widthNeutralIconKeys, resettingShrinkLevel: false)

        // Numbering and display order are decided while the snapshot is built,
        // so these need a rebuild rather than only a rerender. The
        // show-all-displays toggle gates the display order settings, so it
        // rebuilds too.
        let snapshotKeys: [Defaults._AnyKey] = [
            KeySpecs.localSpaceNumbers.anyKey(suite: store.suite),
            KeySpecs.displayOrder.anyKey(suite: store.suite),
            KeySpecs.preserveSystemSpaceNumbers.anyKey(suite: store.suite),
            KeySpecs.screenOrderNumbering.anyKey(suite: store.suite),
            KeySpecs.showAllDisplays.anyKey(suite: store.suite),
        ]
        preferenceObservationTasks.append(Task { [weak self] in
            for await _ in Defaults.updates(snapshotKeys, initial: false) {
                guard !Task.isCancelled
                else { return }
                self?.appState.forceSpaceUpdate()
            }
        })

        // Non-icon keys are read through the memo cache too (e.g. per scroll
        // event), so external defaults writes must still drop the cache even
        // though no icon rebuild is needed
        let nonIconKeys = store.nonIconKeys
        preferenceObservationTasks.append(Task { [weak self] in
            for await _ in Defaults.updates(nonIconKeys, initial: false) {
                // Same coalescing as above: a slider drag writes continuously,
                // and each invalidation drops every memoized value
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled
                else { return }
                self?.store.invalidateCachedValues()
                self?.updateTrackpadSwipes()
            }
        })
    }

    /// Rebuilds the icon whenever one of `keys` changes, optionally returning
    /// the shrink ladder to the top first.
    ///
    /// The invalidation covers writes that bypass `DefaultsStore` and its
    /// memo - an external `defaults write` - and is harmless for the writes
    /// that went through it.
    private func observePreferences(_ keys: [Defaults._AnyKey], resettingShrinkLevel: Bool) {
        let updates = Defaults.updates(keys, initial: false)
        preferenceObservationTasks.append(Task { [weak self] in
            for await _ in updates {
                // 16ms ≈ one frame at 60 FPS; coalesces rapid changes into a single update
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled
                else { return }
                self?.store.invalidateCachedValues()
                self?.appState.renderer.invalidateIconCache()
                if resettingShrinkLevel {
                    self?.updateShrinkObservation()
                    self?.resetShrinkLevel()
                }
                self?.updateStatusBarIcon()
            }
        })
    }

    // MARK: - SPUUpdaterDelegate

    /// Queried on every update check, so flipping the settings toggle takes
    /// effect without a restart. Items tagged with a channel in the appcast
    /// are invisible unless their channel is returned here.
    nonisolated func allowedChannels(for _: SPUUpdater) -> Set<String> {
        // Sparkle calls updater-delegate methods on the main thread
        MainActor.assumeIsolated {
            store.includeNightlyUpdates ? ["nightly"] : []
        }
    }

    /// Nightly-aware comparison, since Sparkle's standard comparator treats
    /// every nightly of the same base version as equal. With nightlies off,
    /// any stable release also outranks any nightly, so a user leaving the
    /// nightly channel is offered the latest stable release even though its
    /// version number is lower.
    nonisolated func versionComparator(for _: SPUUpdater) -> SUVersionComparison? {
        MainActor.assumeIsolated {
            NightlyAwareVersionComparator(stableOutranksAnyNightly: !store.includeNightlyUpdates)
        }
    }

    /// Opens the update window only if the new channel has something newer
    private func probeUpdateChannel() {
        guard let updater = updaterController?.updater else {
            return
        }
        guard !updater.sessionInProgress else {
            channelProbePending = true
            return
        }
        channelProbePending = false
        isProbingChannel = true
        channelProbeFoundUpdate = false
        updater.checkForUpdateInformation()
    }

    nonisolated func updater(_: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.versionString
        MainActor.assumeIsolated {
            updateStatus.recordFound(version: version)
            if isProbingChannel {
                channelProbeFoundUpdate = true
            }
        }
    }

    nonisolated func updaterDidNotFindUpdate(_: SPUUpdater) {
        MainActor.assumeIsolated {
            updateStatus.recordNone()
        }
    }

    /// Skipping a version forgets it. Dismissing keeps it pending, so the
    /// Settings button still offers it.
    nonisolated func updater(
        _: SPUUpdater,
        userDidMake choice: SPUUserUpdateChoice,
        forUpdate _: SUAppcastItem,
        state _: SPUUserUpdateState
    ) {
        MainActor.assumeIsolated {
            if choice == .skip {
                updateStatus.recordNone()
            }
        }
    }

    nonisolated func updater(
        _: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error _: (any Error)?
    ) {
        MainActor.assumeIsolated {
            if updateCheck == .updateInformation, isProbingChannel {
                isProbingChannel = false
                if channelProbeFoundUpdate {
                    actionHandler.checkForUpdates()
                    return
                }
            }
            if channelProbePending {
                probeUpdateChannel()
            }
        }
    }

    // MARK: - SPUStandardUserDriverDelegate

    nonisolated var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _: Bool,
        forUpdate _: SUAppcastItem,
        state _: SPUUserUpdateState
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.isShowingUpdate = true
            NSApp.setActivationPolicy(.regular)
        }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        DispatchQueue.main.async { [weak self] in
            self?.isShowingUpdate = false
            self?.restoreAccessoryPolicyIfIdle()
        }
    }

    /// Demoting deactivates the app, so wait until Settings closes
    private func restoreAccessoryPolicyIfIdle() {
        guard NSApp.activationPolicy() == .regular,
              !isShowingUpdate,
              settingsCoordinator?.isWindowVisible != true
        else {
            return
        }
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: - Menu Configuration

    /// Test hook to configure the menu bar icon. In production, this is called from applicationDidFinishLaunching.
    func configureMenuBarIcon() {
        statusMenu = MenuBuilder.buildMenu(
            target: actionHandler,
            labelField: statusMenuLabelField,
            spaceItems: statusMenuSpaceItems
        )
        toolTipRestore?.cancel()
        statusBarItem?.button?.toolTip = AppInfo.appName
        statusBarItem?.button?.target = self
        statusBarItem?.button?.action = #selector(statusBarButtonClicked(_:))
        statusBarItem?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        spaceReorder?.stop()
        spaceReorder = nil
        // Remove any previous monitors: this is re-invoked by tests
        if let interactionMonitor {
            NSEvent.removeMonitor(interactionMonitor)
        }
        let interactions: NSEvent.EventTypeMask = [
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .otherMouseUp, .flagsChanged,
        ]
        interactionMonitor = NSEvent
            .addLocalMonitorForEvents(matching: interactions.union(.keyDown)) { [weak self] event in
                guard let self else {
                    return event
                }
                return handleStatusInteraction(event)
            }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleScrollEvent(event, in: self?.statusBarItem?.button) ?? event
        }
        if let globalScrollMonitor {
            NSEvent.removeMonitor(globalScrollMonitor)
            self.globalScrollMonitor = nil
        }
        if let globalInteractionMonitor {
            NSEvent.removeMonitor(globalInteractionMonitor)
            self.globalInteractionMonitor = nil
        }
        if statusItemEventsArriveOutOfProcess {
            globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                _ = self?.handleScrollEvent(event, in: self?.statusBarItem?.button)
            }
            globalInteractionMonitor = NSEvent.addGlobalMonitorForEvents(matching: interactions) { [weak self] event in
                _ = self?.handleStatusInteraction(event)
            }
        }
        startSpaceHover()
        updateStatusBarIcon()
    }

    // MARK: - Hover

    private func startSpaceHover() {
        spaceHover?.stop()
        spaceHover = nil
        guard let button = statusBarItem?.button else {
            return
        }
        let hover = SpaceHover { [weak self] point in
            self?.switchableSpaceID(atScreenPoint: point)
        } onChange: { [weak self] in
            self?.redrawHighlight()
        }
        // The window is as tall as the menu bar, and the button is not
        hover.start(on: button.window?.contentView ?? button)
        spaceHover = hover
    }

    /// The Space a left click at `point` would switch to right now. Nil when
    /// the click would do anything else, so a highlight never promises a
    /// switch that will not happen.
    private func switchableSpaceID(atScreenPoint point: CGPoint) -> Int? {
        guard let button = statusBarItem?.button, let window = button.window,
              let screen = window.screen, statusBarItem.menu == nil, NSApp.modalWindow == nil,
              spaceReorder?.isDragging != true, spaceReorder?.verifying != true,
              !areSpacesMoving, clickSwitchesSpaces
        else {
            return nil
        }
        // A press that began on a Space switches to the one it ends on. One that
        // began elsewhere, such as dragging a window, never does.
        guard NSEvent.pressedMouseButtons == 0 || spaceHover?.spaceID != nil else {
            return nil
        }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard ReorderHitArea(icon: frame, screen: screen.frame).contains(point) else {
            return nil
        }
        let icon = appState.statusBarIcon
        if hoverLayout?.icon !== icon {
            hoverLayout = (icon, appState.statusBarLayout())
        }
        return hoverLayout?.layout.slot(at: point.x - frame.minX)?.spaceID
    }

    /// Whether a left click on a Space's icon switches to it without asking
    /// for anything first.
    var clickSwitchesSpaces: Bool {
        store.leftClickAction == .switchSpace && store.clickToSwitchSpacesChoice == true
            && appState.clicksSelectIndividualSpaces && isCapabilityTrusted() && isProcessTrusted()
    }

    /// Swaps in the highlighted icon without a full refresh: its size and
    /// contents are otherwise those of the icon already installed. A drag in
    /// progress keeps its preview.
    func redrawHighlight() {
        guard transition == nil, let button = statusBarItem?.button else {
            return
        }
        let icon = appState.statusBarIcon(highlighting: spaceHover?.spaceID)
        // The icon can have a new size whose refresh is still on its way.
        // Installing it here would make that refresh look unnecessary.
        guard icon.size.width == statusBarItem.length else {
            updateStatusBarIcon()
            return
        }
        button.image = spaceReorder?.preview(icon) ?? icon
        button.display()
        CATransaction.flush()
    }

    /// Without permission, creating the event tap can raise the system prompt,
    /// so this waits for the live reading rather than trying.
    private func updateSpaceReorder() {
        guard #available(macOS 27, *), appState.clicksSelectIndividualSpaces,
              Accessibility.liveStatus.capabilityTrusted, let button = statusBarItem?.button,
              appState.statusBarLayout().slots.count > 1
        else {
            spaceReorder?.stop()
            spaceReorder = nil
            return
        }
        if let spaceReorder {
            spaceReorder.updateHitAreas()
            return
        }
        spaceReorder = SpaceReorder.install(on: button, appState: appState) { [weak self] in
            self?.suspendStatusToolTip()
        } onClick: { [weak self] x in
            guard self?.areSpacesMoving != true else {
                return
            }
            self?.performLeftClick(at: x)
        }
        spaceReorder?.takesPress = { [weak self] in self?.areSpacesMoving != true }
    }

    /// The tap exists only while it is wanted, as every gesture waits for it.
    private func updateTrackpadSwipes() {
        guard TrackpadSwipeTap.isSupported, store.instantSwipes, SpaceSwitcher.switchesInstantly,
              Accessibility.liveStatus.capabilityTrusted
        else {
            trackpadSwipes?.stop()
            trackpadSwipes = nil
            return
        }
        guard trackpadSwipes == nil else {
            return
        }
        // Hidden Spaces are hidden only from WhichSpace, so a swipe still
        // stops at each of them, and it never wraps around
        let tap = TrackpadSwipeTap { right in
            SpaceSwitcher.switchRelative(goRight: right)
        }
        if tap.start() {
            trackpadSwipes = tap
        }
    }

    private func handleStatusInteraction(_ event: NSEvent) -> NSEvent? {
        guard let button = statusBarItem?.button, let window = button.window else {
            return event
        }
        if event.type == .otherMouseUp {
            return handleMiddleClickEvent(event, in: button)
        }
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) {
            trackPress(ofButton: event.buttonNumber)
        }
        let point = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        if button.bounds.contains(button.convert(point, from: nil)) {
            suspendStatusToolTip()
        }
        return event
    }

    /// The reorder tap consumes the press before AppKit can cancel its hover
    /// timer. Keep the tooltip off through the real release, even if the
    /// status item host sends a synthetic mouse-up while the button is down.
    private func suspendStatusToolTip() {
        guard let button = statusBarItem?.button else {
            return
        }
        button.toolTip = nil
        toolTipRestore?.cancel()
        toolTipRestore = Task { [weak self, weak button] in
            repeat {
                do {
                    try await Task.sleep(for: .milliseconds(200))
                } catch {
                    return
                }
            } while self?.spaceReorder?.isPressed == true || NSEvent.pressedMouseButtons != 0 ||
                !NSEvent.modifierFlags.isDisjoint(with: [.control, .command, .option, .shift])
            button?.toolTip = AppInfo.appName
        }
    }

    /// Handles middle-click on the status bar item.
    /// Returns nil when the event is consumed; otherwise returns the original event.
    func handleMiddleClickEvent(_ event: NSEvent, in button: NSView?) -> NSEvent? {
        // Middle-clicks over the status item arrive via the global monitor on
        // macOS 27, where locationInWindow is not in the button's window
        guard event.buttonNumber == 2, let button, Self.clickTargetsStatusItem(
            eventWindow: event.window,
            statusItemWindow: button.window
        ) else {
            return event
        }
        let location = button.convert(event.statusItemLocation(in: button.window), from: nil)
        guard button.isMousePoint(location, in: button.bounds) else {
            return event
        }
        // A second action would stack on the alert awaiting an answer
        guard NSApp.modalWindow == nil, spaceReorder?.verifying != true,
              takesClick(ofButton: event.buttonNumber)
        else {
            return nil
        }
        performClickAction(store.middleClickAction, atX: Double(location.x))
        return nil
    }

    /// Whether a middle-click can be over the status item. A local click in
    /// another of the app's windows carries that window's coordinates, which
    /// would land on an unrelated icon. Global clicks carry no window.
    static func clickTargetsStatusItem(eventWindow: NSWindow?, statusItemWindow: NSWindow?) -> Bool {
        eventWindow.map { $0 === statusItemWindow } ?? true
    }

    /// Runs a click action against the icon at `x`, in the status item's
    /// coordinates. Left clicks that switch Spaces go through
    /// `handleLeftClick` instead, which owns the click-to-switch prompt.
    func performClickAction(_ action: ClickAction, atX x: Double) {
        switch action {
        case .switchSpace:
            guard hasSpaceControlPermission() else {
                return
            }
            switchToSpace(atX: x)
        case .closeSpace:
            guard hasSpaceControlPermission() else {
                return
            }
            // Only a Space's own icon names a Space to close. Falling back to
            // the cached current Space could close one CGS has just left
            guard let spaceID = ownIconSpaceID(atX: x) else {
                NSSound.beep()
                return
            }
            closeSpaceAction(spaceID)
        case .hideSpace:
            // Hiding the active Space changes nothing until it is left, which
            // would make the click look ignored
            guard let spaceID = ownIconSpaceID(atX: x), !appState.isActiveSpace(spaceID),
                  appState.hideSpace(spaceID)
            else {
                NSSound.beep()
                return
            }
        case .missionControl:
            missionControlNotificationSender("com.apple.expose.awake" as CFString)
        case .showMenu:
            showStatusMenu(atX: x)
        case .nothing:
            break
        }
    }

    /// Whether an action that drives Spaces may run. Asks for permission when
    /// it is missing, and recovers when it was revoked while running.
    private func hasSpaceControlPermission() -> Bool {
        guard isProcessTrusted() else {
            Self.logger.info("click needs accessibility permission")
            actionHandler.requestAccessibility()
            return false
        }
        guard isCapabilityTrusted() else {
            Self.logger.info("click blocked: permission revoked while running")
            // The frozen trust flag still reads trusted, so the request
            // flow's tccutil reset must stay unreachable from this state
            Accessibility.recoverFromRevocation()
            return false
        }
        return true
    }

    /// Handles scroll over the status bar item and switches at most one Space per
    /// event: scroll up goes right, scroll down goes left.
    /// Horizontal scrolls follow the Mission Control swipe convention - fingers
    /// left = right, fingers right = left - and the dominant enabled axis of
    /// each event wins. A cooldown between switches keeps flicks to a single hop.
    /// Returns nil when the event is consumed; otherwise returns the original event.
    func handleScrollEvent(_ event: NSEvent, in button: NSView?) -> NSEvent? {
        if spaceReorder?.isPressed == true || spaceReorder?.verifying == true {
            return event
        }
        // Scroll events over the status item arrive via the global monitor on
        // macOS 27, where locationInWindow is not in the button's window, so
        // the on-screen mouse position is the only reliable containment source.
        guard let button else {
            return event
        }
        let locationInWindow = event.statusItemLocation(in: button.window)
        guard button.isMousePoint(button.convert(locationInWindow, from: nil), in: button.bounds) else {
            return event
        }
        suspendStatusToolTip()
        let verticalEnabled = store.verticalScrollEnabled
        let horizontalEnabled = store.horizontalScrollEnabled
        guard verticalEnabled || horizontalEnabled else {
            return event
        }
        // Ignore momentum-phase events so a trackpad flick doesn't skip several Spaces
        guard event.momentumPhase.isEmpty else {
            return nil
        }
        // Each gesture starts from a clean slate so leftovers don't carry over
        if event.phase == .began {
            scrollAccumulator = 0
        }
        // Swallow the tail of a gesture right after a switch
        guard event.timestamp - lastScrollSwitchTimestamp >= Self.scrollSwitchCooldown else {
            scrollAccumulator = 0
            return nil
        }

        // Normalize the dominant enabled axis into "positive = Space on the right":
        // scroll up goes right, and a leftward scroll (negative deltaX) pushes
        // the Space strip left to reveal it, matching the system swipe
        let precise = event.hasPreciseScrollingDeltas
        let rawVertical = (precise ? event.scrollingDeltaY : event.deltaY) * (verticalEnabled ? 1 : 0)
        let rawHorizontal = (precise ? event.scrollingDeltaX : event.deltaX) * (horizontalEnabled ? 1 : 0)
        var delta: Double
        if abs(rawHorizontal) > abs(rawVertical) {
            delta = -rawHorizontal
            if store.invertHorizontalScroll {
                delta.negate()
            }
        } else {
            delta = rawVertical
            if store.invertVerticalScroll {
                delta.negate()
            }
        }
        guard delta != 0 else {
            return nil
        }

        let shouldSwitch: Bool
        let goRight: Bool
        if precise {
            // Trackpads emit many small deltas per gesture; accumulate to a
            // threshold scaled by the sensitivity preference
            scrollAccumulator += delta
            let threshold = Self.scrollSpaceBaseThreshold * 100.0 / store.scrollSensitivity
            shouldSwitch = abs(scrollAccumulator) >= threshold
            goRight = scrollAccumulator > 0
            if shouldSwitch {
                scrollAccumulator = 0
            }
        } else {
            // Mouse wheels emit one event per notch; step directly
            shouldSwitch = true
            goRight = delta > 0
        }
        if shouldSwitch {
            // Revoked mid-session: the frozen trust flag still reads trusted,
            // so the switch would silently no-op; deep-link System Settings
            // once instead, matching clicks and hotkeys
            if isProcessTrusted(), !isCapabilityTrusted() {
                if !scrollOpenedSettingsForRevocation {
                    scrollOpenedSettingsForRevocation = true
                    Accessibility.recoverFromRevocation()
                }
                return nil
            }
            lastScrollSwitchTimestamp = event.timestamp
            let switched = relativeSpaceSwitchAction(goRight, store.scrollWrapAround, appState.hiddenSpaceIDs)
            // Gesture phases indicate direct touch interaction more reliably
            // than precise deltas, which smooth-scrolling mice can also emit.
            if switched, !event.phase.isEmpty, store.scrollHapticFeedback {
                scrollHapticAction(store.scrollHapticIntensity)
            }
        }
        return nil
    }

    @objc private func statusBarButtonClicked(_ button: NSStatusBarButton) {
        guard spaceReorder?.verifying != true else {
            return
        }
        // Status item clicks still arrive while an alert runs modally, and a
        // second click would stack another alert on the one awaiting an answer
        guard NSApp.modalWindow == nil else {
            Self.logger.info("click ignored: alert open")
            return
        }
        guard let event = NSApp.currentEvent else {
            Self.logger.info("click ignored: no current event")
            return
        }
        guard takesClick(ofButton: event.type == .rightMouseUp ? 1 : 0) else {
            Self.logger.info("click ignored: icons moving")
            return
        }
        // Status item click events report the button center as their
        // locationInWindow on macOS 27, so the on-screen mouse position is
        // the only reliable source for per-slot hit testing.
        let clickX = Double(button.convert(event.statusItemLocation(in: button.window), from: nil).x)
        if event.isControlClick {
            // Control-click always opens the menu, so it stays reachable
            // whatever the right-click action is
            showStatusMenu(atX: clickX)
        } else if event.type == .rightMouseUp {
            performClickAction(store.rightClickAction, atX: clickX)
        } else if event.isOptionClick {
            actionHandler.openSettingsWindow()
        } else {
            performLeftClick(at: clickX)
        }
    }

    private func performLeftClick(at clickX: Double) {
        if store.leftClickAction == .switchSpace {
            handleLeftClick(atX: clickX)
        } else {
            performClickAction(store.leftClickAction, atX: clickX)
        }
    }

    /// Resolves what a left click is allowed to do. A preference set to off
    /// stays off without asking. The first click with nothing set asks
    /// whether to turn click-to-switch on and records the answer, so a
    /// decline is never asked again and never leads to a permission request.
    /// Turning it on moves straight to any permission step still needed, but
    /// that click switches nothing. Without permission the click leads to the
    /// permission request, which records the answer itself.
    func resolveClickPermission() -> ClickPermission {
        guard store.clickToSwitchSpacesChoice != false else {
            Self.logger.info("click ignored: click to switch is off")
            return .disabled
        }

        var enabledByPrompt = false
        if store.clickToSwitchSpacesChoice == nil {
            let accepted = clickToSwitchPrompt()
            SettingsConstraints.setClickToSwitchSpaces(accepted, store: store)
            Self.logger.info("click to switch prompt accepted: \(accepted)")
            guard accepted else {
                return .disabled
            }
            enabledByPrompt = true
        }

        guard isProcessTrusted() else {
            Self.logger.info("click needs accessibility permission")
            return .needsRequest
        }

        guard isCapabilityTrusted() else {
            Self.logger.info("click blocked: permission revoked while running")
            return .revoked
        }

        return enabledByPrompt ? .enabled : .granted
    }

    private func handleLeftClick(atX x: Double) {
        switch resolveClickPermission() {
        case .disabled, .enabled:
            return
        case .granted:
            break
        case .needsRequest:
            actionHandler.requestAccessibilityForClickToSwitch()
            return
        case .revoked:
            // The frozen trust flag still reads trusted, so the request
            // flow's tccutil reset must stay unreachable from this state
            Accessibility.recoverFromRevocation()
            return
        }
        switchToSpace(atX: x)
    }

    /// Switches to the Space whose icon sits at `x`. Single-icon, shrunk and
    /// fallback layouts open the picker so a click can reach Spaces that are
    /// not visible in the menu bar.
    private func switchToSpace(atX clickX: Double) {
        let layout = appState.statusBarLayout()
        guard appState.clicksSelectIndividualSpaces, !layout.slots.isEmpty else {
            let allSpaces = store.showAllSpaces
            let slotCount = layout.slots.count
            Self.logger.info("picker fallback: showAllSpaces \(allSpaces), slots \(slotCount)")
            showSpacePickerMenu()
            return
        }

        guard let slot = layout.slot(at: clickX) else {
            let width = layout.totalWidth
            Self.logger.info("click ignored: no slot at x \(clickX) of width \(width)")
            return
        }

        // Fullscreen Spaces are addressed by their managed Space ID.
        if slot.targetSpace == nil {
            SpaceSwitcher.selectFullscreenSpace(slot.spaceID, fromStatusItemClick: true)
            return
        }

        SpaceSwitcher.switchToSpace(id: slot.spaceID, fromStatusItemClick: true)
    }

    // MARK: - Auto Shrink

    /// Schedules the reading that decides whether the menu bar dropped the
    /// status item for lack of room.
    ///
    /// Assigning an image relayouts the bar and the item reads as off screen
    /// while that happens, so the reading waits for it to settle. Each render
    /// replaces any pending reading after a layout change. Unchanged refreshes
    /// keep the pending reading so a notification burst cannot postpone it.
    /// Internal so tests can exercise scheduling without a real status item.
    func scheduleEvictionCheck(afterLayoutChange: Bool = true) {
        if !afterLayoutChange, pendingEvictionCheck != nil {
            return
        }
        pendingEvictionCheck?.cancel()
        pendingEvictionCheck = nil
        // Nothing to schedule once the icon is as small as it goes, unless
        // the detector still needs a reliable reading to finalise neighbour
        // tracking or reconsider the full-size icon after a Space change
        guard store.shrinkIconToFit,
              appState.shrinkLevel.next != nil || evictionDetector.awaitingSettledReading
        else {
            return
        }
        if afterLayoutChange {
            evictionDetector.beginSettling(now: Date())
        }
        let delay = max(0, evictionDetector.evictionCheckDate.timeIntervalSinceNow)
        pendingEvictionCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else {
                return
            }
            self?.pendingEvictionCheck = nil
            self?.applyEvictionReading()
        }
    }

    /// Applies a settled menu-bar reading, shrinking an evicted icon or
    /// restoring one after neighbours disappear or its full width decreases.
    ///
    /// The reading that matters is a relative one. Running out of room takes
    /// this app's item off screen and leaves its neighbours behind, so the
    /// menu bar going dark altogether - a fullscreen Space, auto-hide,
    /// Mission Control, the lock screen, display sleep - reads as no eviction
    /// at all and leaves the icon alone.
    ///
    /// The two halves come from different sources because neither can answer
    /// both. The WindowServer does not attribute a status item to the app that
    /// created it, so this app's own status window never appears in the window
    /// list and its absence there says nothing; occlusion answers for it
    /// instead, and is only observable for windows this process owns.
    private func applyEvictionReading() {
        guard store.shrinkIconToFit,
              let statusBarItem, statusBarItem.isVisible,
              let window = statusBarItem.button?.window
        else {
            return
        }
        let ownIsOnScreen = window.occlusionState.contains(.visible)
        if ownIsOnScreen, let bounds = window.screen.flatMap(Self.displayBounds) {
            lastKnownStatusDisplay = bounds
        }
        guard let bounds = lastKnownStatusDisplay ?? window.screen.flatMap(Self.displayBounds) else {
            return
        }

        let snapshot = StatusWindowSnapshot(
            ownWindowIsOnScreen: ownIsOnScreen,
            neighbours: menuBarVisibilityProbe.neighbours(onDisplay: bounds),
            sessionIsActive: sessionIsActive
        )
        let installedWidth = statusBarItem.length
        guard let level = evictionDetector.apply(snapshot, now: Date(), isNarrower: { candidate in
            appState.renderer.iconWidth(at: candidate) < installedWidth
        }) else {
            return
        }
        if level == .full {
            Self.logger.info("menu bar has room again, restoring the icon")
        } else {
            Self.logger.info("menu bar dropped the icon, shrinking to level \(level.rawValue)")
        }
        appState.shrinkLevel = level
    }

    /// Neighbours can resize on either side without moving or hiding our window.
    /// Sample only while the icon is shrunk and the menu bar is visible.
    private func observeNeighbourWidths() {
        guard store.shrinkIconToFit, appState.shrinkLevel != .full else {
            stopObservingNeighbourWidths()
            return
        }
        guard neighbourWidthTask == nil else {
            return
        }
        neighbourWidthTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
                guard !Task.isCancelled, let self else {
                    return
                }
                if sessionIsActive, statusBarItem?.button?.window?.occlusionState.contains(.visible) == true {
                    applyEvictionReading()
                }
            }
        }
    }

    private func stopObservingNeighbourWidths() {
        neighbourWidthTask?.cancel()
        neighbourWidthTask = nil
    }

    /// The display a screen occupies, in the coordinate system the window list
    /// reports bounds in.
    private static func displayBounds(of screen: NSScreen) -> CGRect? {
        guard let number = screen.deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")
        ] as? NSNumber else {
            return nil
        }
        return CGDisplayBounds(CGDirectDisplayID(number.uint32Value))
    }

    /// Returns the icon to full size so a layout with room again gets it back.
    private func resetShrinkLevel() {
        evictionDetector.reset()
        appState.shrinkLevel = .full
    }

    /// Defers eviction detection until an animated Space transition has
    /// finished. Mission Control can hide this status window a frame before
    /// its neighbours; sampling that transient state strips custom styling by
    /// incorrectly advancing the shrink ladder.
    private func handleSnapshotDidChange() {
        evictionDetector.beginSpaceTransition(now: Date())
        scheduleEvictionCheck()
    }

    private func updateShrinkObservation() {
        if store.shrinkIconToFit {
            if evictionObservationTasks.isEmpty {
                startObservingIconVisibility()
            }
        } else if !evictionObservationTasks.isEmpty {
            stopObservingIconVisibility()
        }
    }

    private func stopObservingIconVisibility() {
        appState.onSnapshotDidChange = nil
        stopObservingNeighbourWidths()
        pendingEvictionCheck?.cancel()
        pendingEvictionCheck = nil
        for task in evictionObservationTasks {
            task.cancel()
        }
        evictionObservationTasks.removeAll()
        lastKnownStatusDisplay = nil
    }

    /// Watches for the icon being dropped by something other than this app.
    ///
    /// Eviction is usually somebody else's doing: another app adds a status
    /// item, or the frontmost app's menus grow wider. Neither changes anything
    /// WhichSpace draws, so neither produces a render, and a check scheduled
    /// only from `updateStatusBarIcon` would not run until the next Space
    /// switch. The status window posts an occlusion change in both cases.
    ///
    /// Screen parameter changes get their own reset: they alter the room
    /// available without necessarily changing the Space snapshot, which
    /// `AppState.applySnapshot` drops when equal.
    private func startObservingIconVisibility() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        sessionIsActive = session?["CGSSessionScreenIsLocked"] as? Bool != true
        appState.onSnapshotDidChange = { [weak self] in
            self?.handleSnapshotDidChange()
        }

        if let window = statusBarItem?.button?.window {
            let occlusionChanges = Self.notifications(
                named: NSWindow.didChangeOcclusionStateNotification, object: window
            )
            evictionObservationTasks.append(Task { [weak self] in
                for await _ in occlusionChanges {
                    self?.scheduleEvictionCheck()
                }
            })
        }

        evictionObservationTasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didChangeScreenParametersNotification
            ) {
                self?.lastKnownStatusDisplay = nil
                self?.resetShrinkLevel()
            }
        })

        // The lock screen, the screensaver and a sleeping display are the one
        // case the neighbour count cannot rule out: measured on a locked
        // screen the display keeps 4 to 20 status windows drawn while this
        // app's occlusion drops, which reads exactly like running out of room.
        for (name, active) in Self.sessionActivityNotifications {
            evictionObservationTasks.append(Task { [weak self] in
                for await _ in Self.distributedNotifications(named: name) {
                    self?.sessionIsActive = active
                }
            })
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for (name, active) in [
            (NSWorkspace.screensDidSleepNotification, false),
            (NSWorkspace.screensDidWakeNotification, true),
        ] {
            evictionObservationTasks.append(Task { [weak self] in
                for await _ in workspaceCenter.notifications(named: name) {
                    self?.sessionIsActive = active
                }
            })
        }
    }

    /// Distributed notifications naming a session state the icon must not be
    /// judged in, paired with the state they announce.
    private static let sessionActivityNotifications: [(String, Bool)] = [
        ("com.apple.screenIsLocked", false),
        ("com.apple.screenIsUnlocked", true),
        ("com.apple.screensaver.didstart", false),
        ("com.apple.screensaver.didstop", true),
    ]

    /// Bridges a distributed notification into an async sequence; there is no
    /// native async API for that centre.
    private static func distributedNotifications(named name: String) -> AsyncStream<Void> {
        AsyncStream { continuation in
            nonisolated(unsafe) let observer = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { _ in
                continuation.yield()
            }
            continuation.onTermination = { @Sendable _ in
                DistributedNotificationCenter.default().removeObserver(observer)
            }
        }
    }

    /// Bridges a notification for a specific non-Sendable object into an async
    /// sequence, matching how `AppState` observes its distributed notifications.
    private static func notifications(named name: Notification.Name, object: NSWindow) -> AsyncStream<Void> {
        AsyncStream { continuation in
            nonisolated(unsafe) let observer = NotificationCenter.default.addObserver(
                forName: name, object: object, queue: .main
            ) { _ in
                continuation.yield()
            }
            continuation.onTermination = { @Sendable _ in
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    /// Pops up a menu listing every Space on the current display, each item
    /// rendered exactly like its status bar icon, with the active Space checked.
    private func showSpacePickerMenu() {
        let entries = appState.spacePickerEntries()
        // A single Space leaves nothing to switch to
        guard entries.count > 1 else {
            Self.logger.info("no picker: \(entries.count) Space(s) available")
            return
        }
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: entries,
            style: appState.store.spacePickerStyle,
            emptyIndicator: appState.store.spacePickerEmptyIndicator,
            target: actionHandler
        )
        showStatusMenu(menu)
    }

    /// Targets the field at the right-clicked Space, or the current one when
    /// the click landed on no slot, captured at open so a Space change while
    /// the menu is up cannot retarget it. Scope is the display override when
    /// several displays are attached or one already exists, else the shared
    /// map, so the field edits the value the menu bar shows. Escape restores
    /// the stored value untouched.
    func prepareStatusMenuLabelField(spaceID: Int? = nil) {
        let store = store
        guard let target = appState.spaceTarget(forSpaceID: statusMenuSpaceID(spaceID)) else {
            statusMenuLabelField.configure(currentLabel: nil, isEnabled: false, onChange: { _ in }, onRevert: {})
            return
        }
        let hasOverride = store.displaySpaceLabels[target.displayID]?[target.position] != nil
        let usesDisplayScope = appState.allDisplaysSpaceInfo.count > 1 || hasOverride
        let key = (position: target.position, displayID: usesDisplayScope ? target.displayID : nil)
        let stored = SpacePreferences.storedLabel(forSpace: key.position, display: key.displayID, store: store)
        statusMenuLabelField.configure(
            currentLabel: SpacePreferences.label(forSpace: key.position, display: key.displayID, store: store),
            placeholder: target.defaultLabel,
            onChange: { text in
                ScriptingHelpers.setLabel(text, at: key, store: store)
            },
            onRevert: {
                SpacePreferences.setLabel(stored, forSpace: key.position, display: key.displayID, store: store)
            }
        )
    }

    /// Points the Close Space item at the Space whose icon the menu opened
    /// over. The item is hidden without one, when that Space cannot close,
    /// or when accessibility permission is missing.
    func prepareStatusMenuCloseSpaceItem(spaceID: Int?) {
        let closable = spaceID.map { isProcessTrusted() && isCapabilityTrusted() && canCloseSpace($0) } ?? false
        let item = statusMenuSpaceItems.close
        item.representedObject = spaceID
        item.target = self
        item.action = closable ? #selector(closeStatusMenuSpace(_:)) : nil
        item.isHidden = !closable
        statusMenuSpaceItems.updateSeparators()
    }

    /// Points the Hide Space item at the Space whose icon the menu opened over,
    /// and lists the other hidden Spaces. A hidden Space, whose icon only shows
    /// because it is active, gets Show Space instead. A lone Space and a single
    /// icon get neither, as that icon always shows.
    func prepareStatusMenuHideSpaceItems(spaceID: Int?) {
        let visibility = statusMenuSpaceItems.visibility
        visibility.representedObject = spaceID
        visibility.target = self
        let isHidden = spaceID.map(appState.hiddenSpaceIDs.contains) ?? false
        statusMenuSpaceItems.offersShow = isHidden
        let isLone = appState.allDisplaysSpaceInfo.reduce(0) { $0 + $1.entries.count } < 2
        let isOffered = !isLone && (isHidden || spaceID.map(appState.canHideSpace) ?? false)
        let action = isHidden ? #selector(showHiddenSpace(_:)) : #selector(hideStatusMenuSpace(_:))
        visibility.action = isOffered ? action : nil
        visibility.isHidden = !isOffered

        // Show Space already covers the Space the menu opened over
        let entries = appState.hiddenSpaceEntries().filter { $0.spaceID != spaceID }
        let hidden = statusMenuSpaceItems.hidden
        hidden.submenu = MenuBuilder.buildHiddenSpacesMenu(
            entries: entries,
            target: self,
            showAction: #selector(showHiddenSpace(_:)),
            showAllAction: #selector(showAllHiddenSpaces(_:))
        )
        hidden.isHidden = entries.isEmpty
        statusMenuSpaceItems.updateSeparators()
    }

    @objc private func hideStatusMenuSpace(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? Int else {
            return
        }
        appState.hideSpace(spaceID)
    }

    @objc private func showHiddenSpace(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? Int else {
            return
        }
        appState.showSpace(spaceID)
    }

    @objc private func showAllHiddenSpaces(_: NSMenuItem) {
        appState.showAllHiddenSpaces()
    }

    @objc private func closeStatusMenuSpace(_ sender: NSMenuItem) {
        guard let spaceID = sender.representedObject as? Int, hasSpaceControlPermission() else {
            return
        }
        closeSpaceAction(spaceID)
    }

    /// The Space a status menu opened over `spaceID` acts on: that Space, or
    /// the current one when the click landed on no slot.
    private func statusMenuSpaceID(_ spaceID: Int?) -> Int {
        spaceID ?? appState.menuBarDisplays.fallbackDisplay?.activeSpaceID ?? appState.currentSpaceID
    }

    /// Opens the status menu with its Space rows aimed at the icon at `x`.
    private func showStatusMenu(atX x: Double) {
        prepareStatusMenuLabelField(spaceID: slotSpaceID(atX: x))
        let ownIconSpaceID = ownIconSpaceID(atX: x)
        prepareStatusMenuCloseSpaceItem(spaceID: ownIconSpaceID)
        prepareStatusMenuHideSpaceItems(spaceID: ownIconSpaceID)
        // Nil until the status item is set up
        guard let statusMenu else {
            return
        }
        showStatusMenu(statusMenu)
    }

    /// The Space a close or hide aimed at `x` acts on: the Space whose own
    /// icon sits there. Nil in single-icon, shrunk and fallback layouts, where
    /// no icon names an inactive Space.
    private func ownIconSpaceID(atX x: Double) -> Int? {
        guard appState.clicksSelectIndividualSpaces else {
            return nil
        }
        return appState.statusBarLayout().slot(at: x)?.spaceID
    }

    /// The Space whose icon sits at `x`, when each Space has its own slot;
    /// nil in single-icon and shrunk layouts.
    private func slotSpaceID(atX x: Double) -> Int? {
        guard store.showAllSpaces, appState.shrinkLevel.showsInactiveSpaces else {
            return nil
        }
        return appState.statusBarLayout().slot(at: x)?.spaceID
    }

    /// Let AppKit anchor the menu below the status item and keep every row
    /// visible. A manually positioned popup can start scrolled past its first row.
    private func showStatusMenu(_ menu: NSMenu) {
        guard let statusBarItem, let button = statusBarItem.button else {
            return
        }
        spaceHover?.clear()
        menu.delegate = self
        statusBarItem.menu = menu
        button.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Keep the menu attached until tracking ends, including on systems
        // that present it asynchronously. Restore custom left/right clicks.
        if statusBarItem?.menu === menu {
            statusBarItem.menu = nil
        }
        menu.delegate = nil
    }

    // MARK: - Status Bar

    /// The single funnel for base-icon refreshes, reached via three routes:
    /// the observation task (snapshot and dark-mode changes), the renderer's
    /// `onIconNeedsUpdate` callback (background occupancy scans), and the
    /// preference observers (settings-window writes and external defaults
    /// edits).
    func updateStatusBarIcon() {
        statusBarIconUpdateCount += 1
        guard let statusBarItem else {
            return
        }
        // Ahead of the unchanged-icon check: the same icon can outlive a
        // change of Space, and the announced label has to follow the Space
        updateStatusBarAccessibilityLabel()
        observeMenuBarAppearance()
        var icon = appState.statusBarIcon(highlighting: spaceHover?.spaceID)
        icon = spaceReorder?.preview(icon) ?? icon
        let imageChanged = statusBarItem.button?.image !== icon
        let wasVisible = statusBarItem.isVisible
        if store.shrinkIconToFit {
            observeNeighbourWidths()
            evictionDetector.recordFullIconWidth(appState.renderer.fullSizeIconWidth())
        }
        // Unchanged refreshes can still notice eviction, but only actual
        // layout changes earn another settling window.
        defer {
            updateSpaceReorder()
            if store.shrinkIconToFit {
                scheduleEvictionCheck(afterLayoutChange: imageChanged || wasVisible != statusBarItem.isVisible)
            }
        }
        // Skip the assignment and forced redraw when the cached icon is
        // already installed (e.g. every submenu open triggers an update)
        guard imageChanged, !animateSpaces() else {
            updateStatusBarVisibility()
            return
        }
        install(icon)
        updateStatusBarVisibility()
    }

    private func install(_ icon: NSImage) {
        statusBarItem.length = icon.size.width
        statusBarItem.button?.image = icon
        // Force immediate redraw - during event tracking (e.g. settings
        // slider drags) AppKit defers display for the status bar button's
        // window, delaying the new icon visibly.
        statusBarItem.button?.display()
        // Force the Core Animation commit - during rapid event streams the
        // run loop never idles, so the beforeWaiting commit observer is
        // starved and drawn frames reach the WindowServer late.
        CATransaction.flush()
    }

    private var areSpacesMoving: Bool {
        CACurrentMediaTime() < spacesSettle
    }

    /// Notes whether a press is on an icon that is still moving. Each button
    /// has its own note, as one can go down while another is held.
    func trackPress(ofButton button: Int) {
        stalePresses &= ~(1 << button)
        if areSpacesMoving {
            stalePresses |= 1 << button
        }
    }

    /// Whether the icon under the pointer is still the one that was pressed.
    private func takesClick(ofButton button: Int) -> Bool {
        defer { stalePresses &= ~(1 << button) }
        return !areSpacesMoving && stalePresses & (1 << button) == 0
    }

    /// Animates Spaces leaving or joining the icon. Returns whether an animation is
    /// drawing the icon, which then ends by installing the current one.
    private func animateSpaces() -> Bool {
        let icon = appState.statusBarIcon
        if let transition, transition.icon === icon, spaceReorder?.isPressed != true {
            return true
        }
        transitionTask?.cancel()
        transition = nil
        // Fitting a crowded menu bar measures the icon each time it changes width
        guard appState.clicksSelectIndividualSpaces, !store.shrinkIconToFit else {
            installedIcon = nil
            return false
        }
        let previous = installedIcon
        let current = (icon: icon, layout: appState.statusBarLayout())
        installedIcon = current
        guard let previous, statusBarItem.isVisible, spaceReorder?.isPressed != true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let started = SpaceTransition(from: previous, to: current, now: CACurrentMediaTime())
        else {
            return false
        }
        transition = started
        spacesSettle = started.settles
        stalePresses |= NSEvent.pressedMouseButtons
        transitionTask = Task { [weak self] in
            while !Task.isCancelled, !started.isFinished(at: CACurrentMediaTime()) {
                self?.install(started.image(at: CACurrentMediaTime()))
                try? await Task.sleep(for: .milliseconds(8))
            }
            guard !Task.isCancelled else {
                return
            }
            self?.transition = nil
            // The update cancels an animation in progress, which this no longer is
            self?.transitionTask = nil
            self?.updateStatusBarIcon()
            try? await Task.sleep(for: .seconds(max(0, started.settles - CACurrentMediaTime())))
            // Unless the Spaces have moved again since
            if self?.spacesSettle == started.settles {
                self?.spaceHover?.update()
            }
        }
        return true
    }

    /// Follows the appearance macOS gives the status item's window, which
    /// tracks the wallpaper. The button's own appearance is unsuitable: AppKit
    /// changes it temporarily while drawing.
    private func observeMenuBarAppearance() {
        let window = statusBarItem?.button?.window
        guard window !== menuBarAppearanceWindow else {
            return
        }
        menuBarAppearanceWindow = window
        menuBarAppearanceObservation = window?.observe(
            \.effectiveAppearance, options: [.initial]
        ) { [weak self] window, _ in
            MainActor.assumeIsolated {
                self?.appState.updateMenuBarAppearance(window.effectiveAppearance)
            }
        }
    }

    /// Names the current Space for VoiceOver. The icon is a drawn bitmap, so
    /// without a label the item announces only the app name. The tooltip is
    /// left naming the app: an explicit accessibility label takes precedence
    /// over the one AppKit would otherwise derive from the tooltip, so the
    /// two can say different things. A fallback names the Space it shows on
    /// the main display, even when another display has focus.
    func updateStatusBarAccessibilityLabel() {
        guard let button = statusBarItem?.button else {
            return
        }
        let label = appState.renderer.fallbackAccessibilityLabel
            ?? ScriptingHelpers.resolveCurrentLabel(appState: appState, store: store)
        button.setAccessibilityLabel(
            String(format: Localization.accessibilityCurrentSpace, label)
        )
    }

    private func updateStatusBarVisibility() {
        statusBarItem?.isVisible = appState.shouldShowStatusItem
    }
}

/// Version comparison that understands nightly builds. Sparkle's
/// standard comparator discards everything after the first hyphen, which
/// makes every 1.3.5-tip.N equal to 1.3.5 and to each other, so on its own
/// it can neither update between nightlies nor leave the nightly channel.
///
/// Nightlies are numbered after the stable release they build on
/// (1.3.5-tip.620 follows 1.3.5). Sparkle's out-of-process installer
/// hard-refuses any install whose version is lower than the running one
/// under the standard comparator; the shared base is what makes the
/// channel-exit downgrade below compare as equal and install.
///
/// - Two nightlies with the same base version compare by build counter.
/// - A nightly outranks the stable release of the same base version,
///   since it is built on top of it.
/// - With `stableOutranksAnyNightly` (nightlies turned off), any stable
///   release outranks any nightly, so the latest stable release presents
///   as a regular update - an effective downgrade.
final class NightlyAwareVersionComparator: SUVersionComparison, Sendable {
    private let stableOutranksAnyNightly: Bool

    init(stableOutranksAnyNightly: Bool) {
        self.stableOutranksAnyNightly = stableOutranksAnyNightly
    }

    func compareVersion(_ versionA: String, toVersion versionB: String) -> ComparisonResult {
        let counterA = AppInfo.nightlyBuildNumber(in: versionA)
        let counterB = AppInfo.nightlyBuildNumber(in: versionB)
        let nightlyA = counterA != nil
        let nightlyB = counterB != nil
        if nightlyA != nightlyB, stableOutranksAnyNightly {
            return nightlyA ? .orderedAscending : .orderedDescending
        }
        let base = SUStandardVersionComparator.default.compareVersion(versionA, toVersion: versionB)
        guard base == .orderedSame else {
            return base
        }
        if nightlyA != nightlyB {
            return nightlyA ? .orderedDescending : .orderedAscending
        }
        guard let counterA, let counterB, counterA != counterB else {
            return .orderedSame
        }
        return counterA < counterB ? .orderedAscending : .orderedDescending
    }
}

// MARK: - Update Status

/// Whether a newer version than the running one is known to exist. Any
/// check that finds an update records it, and it stays known until a check
/// finds none, the user skips it, or the running build catches up, so
/// dismissing the update prompt keeps it visible across launches.
@MainActor
@Observable
final class UpdateStatus {
    private let store: DefaultsStore
    private let runningVersion: String
    private(set) var isUpdateAvailable = false

    init(
        store: DefaultsStore,
        runningVersion: String = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    ) {
        self.store = store
        self.runningVersion = runningVersion
        refresh()
    }

    /// Records the build version of an update a check found.
    func recordFound(version: String) {
        store.availableUpdateVersion = version
        refresh()
    }

    /// Forgets any pending update, after a check found none or the user
    /// skipped it.
    func recordNone() {
        store.availableUpdateVersion = ""
        refresh()
    }

    private func refresh() {
        let pending = store.availableUpdateVersion
        isUpdateAvailable = Self.isOutOfDate(
            running: runningVersion,
            pending: pending,
            stableOutranksAnyNightly: !store.includeNightlyUpdates
        )
        // Installing the pending version, or a newer one, settles it
        if !pending.isEmpty, !isUpdateAvailable {
            store.availableUpdateVersion = ""
        }
    }

    /// Whether the pending version is newer than the running one, compared
    /// the way Sparkle compares them.
    nonisolated static func isOutOfDate(running: String, pending: String, stableOutranksAnyNightly: Bool) -> Bool {
        guard !pending.isEmpty, !running.isEmpty else {
            return false
        }
        let comparator = NightlyAwareVersionComparator(stableOutranksAnyNightly: stableOutranksAnyNightly)
        return comparator.compareVersion(running, toVersion: pending) == .orderedAscending
    }
}
