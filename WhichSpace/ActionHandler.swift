import AppKit
import Defaults
import SwiftUI
import UniformTypeIdentifiers

/// Target for status-menu @objc actions, plus the AppKit panel and alert
/// flows the settings window delegates back to the app.
@MainActor
final class ActionHandler: NSObject {
    // MARK: - Dependencies

    private let appState: AppState
    private var launchAtLogin: LaunchAtLoginProvider
    private let chooseFile: @MainActor (NSSavePanel) -> URL?
    private let confirmAction: ConfirmAction

    /// Shows the accessibility permission alert, starts the request when the
    /// user continues, and returns whether they did. Injected so tests never
    /// open the alert or reset the permission.
    private let accessibilityPermissionPrompt: @MainActor () -> Bool

    /// Callback invoked whenever an action needs the status-bar icon refreshed.
    let onStatusBarIconNeedsUpdate: (() -> Void)?

    /// Callback invoked to check for app updates (handled by AppDelegate's Sparkle integration).
    let onCheckForUpdates: (() -> Void)?

    /// Callback invoked to open the settings window (handled by AppDelegate's coordinator).
    let onOpenSettings: (() -> Void)?

    /// Callback invoked by a full reset to clear recorded hotkeys. Injected
    /// so tests never touch the live bindings, which the hotkey library
    /// stores in the host app's standard defaults domain.
    let onResetHotkeys: (() -> Void)?

    /// Callback invoked by a full reset to restore Sparkle's update settings.
    /// Injected because the updater persists them in its own SU* defaults,
    /// outside the store's key list.
    let onResetUpdaterSettings: (() -> Void)?

    /// Convenience accessor for the store via appState.
    private var store: DefaultsStore {
        appState.store
    }

    // MARK: - Initialization

    init(
        appState: AppState,
        launchAtLogin: LaunchAtLoginProvider,
        confirmAction: @escaping ConfirmAction = {
            ConfirmationAlert(message: $0, detail: $1, confirmTitle: $2, isDestructive: $3).runModal()
        },
        chooseFile: @escaping @MainActor (NSSavePanel) -> URL? = ActionHandler.chooseSettingsFile,
        accessibilityPermissionPrompt: @escaping @MainActor () -> Bool = ActionHandler.showAccessibilityPermissionAlert,
        onStatusBarIconNeedsUpdate: (() -> Void)? = nil,
        onCheckForUpdates: (() -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil,
        onResetHotkeys: (() -> Void)? = nil,
        onResetUpdaterSettings: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.launchAtLogin = launchAtLogin
        self.chooseFile = chooseFile
        self.confirmAction = confirmAction
        self.accessibilityPermissionPrompt = accessibilityPermissionPrompt
        self.onStatusBarIconNeedsUpdate = onStatusBarIconNeedsUpdate
        self.onCheckForUpdates = onCheckForUpdates
        self.onOpenSettings = onOpenSettings
        self.onResetHotkeys = onResetHotkeys
        self.onResetUpdaterSettings = onResetUpdaterSettings
        super.init()
    }

    // MARK: - Update Action

    @objc func checkForUpdates() {
        onCheckForUpdates?()
    }

    // MARK: - Settings Window

    @objc func openSettingsWindow() {
        onOpenSettings?()
    }

    // MARK: - Sounds

    /// Explains how custom sounds work and, if confirmed, opens ~/Library/Sounds in Finder.
    @objc func openCustomSoundsFolder() {
        let confirmed = InfoAlert(
            message: Localization.alertCustomSoundsTitle,
            detail: Localization.alertCustomSoundsDetail,
            primaryButtonTitle: Localization.buttonOpen,
            dismissButtonTitle: Localization.buttonCancel
        ).runModal()
        guard confirmed else {
            return
        }
        SoundCatalog.openUserSoundsFolder()
    }

    // MARK: - Settings Import/Export

    static func chooseSettingsFile(_ panel: NSSavePanel) -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    func importSettings(suggestedURL: URL? = nil) {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.json]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false

        openPanel.prompt = Localization.actionImportSettings
        if let suggestedURL {
            openPanel.directoryURL = suggestedURL.deletingLastPathComponent()
            openPanel.message = "\(Localization.labelBackup): \(suggestedURL.lastPathComponent)"
        }

        guard let url = chooseFile(openPanel) else {
            return
        }

        Task {
            do {
                try await ScriptingHelpers.importSettings(from: url, store: store, launchAtLogin: launchAtLogin)
                onStatusBarIconNeedsUpdate?()
            } catch {
                showImportFailedAlert(detail: error.localizedDescription)
            }
        }
    }

    func exportSettings(to destination: URL? = nil) {
        if let destination {
            writeSettings(to: destination) {
                self.confirmAction(
                    Localization.actionExportSettings,
                    destination.path,
                    Localization.buttonReplace,
                    true
                )
            }
            return
        }

        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.json]
        savePanel.prompt = Localization.actionExportSettings
        savePanel.nameFieldStringValue = BackupManager.defaultFilename

        guard let url = chooseFile(savePanel) else {
            return
        }

        writeSettings(to: url)
    }

    private func writeSettings(to url: URL, confirmOverwrite: (() -> Bool)? = nil) {
        do {
            try ScriptingHelpers.exportSettings(
                to: url,
                store: store,
                launchAtLogin: launchAtLogin,
                confirmOverwrite: confirmOverwrite
            )
        } catch {
            showExportFailedAlert(detail: error.localizedDescription)
        }
    }

    /// Puts a bug-report summary on the pasteboard, ready to paste into a
    /// GitHub issue. Separate from the settings export, which carries Space
    /// labels and display identifiers that do not belong in a public thread.
    /// Returns whether the pasteboard accepted it.
    @discardableResult
    @objc func copyDiagnostics() -> Bool {
        !ScriptingHelpers.copyDiagnostics(appState: appState, store: store).isEmpty
    }

    // MARK: - Settings Reset

    /// Returns every preference to the value it ships with, per-Space styling
    /// and Launch at Login included, so the app is left as it was on a fresh
    /// install. Launch at Login is not a defaults key, so it is turned off
    /// alongside the store rather than by it, and Sparkle's update settings
    /// are restored through the updater for the same reason.
    @objc func resetAllSettings() {
        guard confirmAction(
            Localization.confirmResetSettings,
            Localization.detailResetSettings,
            Localization.buttonResetAll,
            true
        ) else {
            return
        }
        store.resetAll()
        launchAtLogin.isEnabled = false
        onResetHotkeys?()
        onResetUpdaterSettings?()
        onStatusBarIconNeedsUpdate?()
    }

    func showImportFailedAlert(detail: String? = nil) {
        showErrorAlert(message: Localization.alertImportFailed, detail: detail)
    }

    func showExportFailedAlert(detail: String? = nil) {
        showErrorAlert(message: Localization.alertExportFailed, detail: detail)
    }

    func showAppearanceFailedAlert(detail: String? = nil) {
        showErrorAlert(message: Localization.alertAppearanceFailed, detail: detail)
    }

    private func showErrorAlert(message: String, detail: String? = nil) {
        let alert = NSAlert()
        alert.useAppIcon()
        alert.messageText = message
        if let detail {
            alert.informativeText = detail
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: Localization.buttonOK)
        alert.runActivatedModal()
    }

    // MARK: - Accessibility

    /// Requests accessibility permission for a left click, recording the
    /// answer as the click-to-switch choice straight away: Continue turns it
    /// on and Cancel turns it off, so a declined click is never asked again.
    /// Recording it at the answer rather than at the grant keeps a later
    /// grant from overriding an off set in Settings meanwhile.
    func requestAccessibilityForClickToSwitch() {
        let accepted = accessibilityPermissionPrompt()
        SettingsConstraints.setClickToSwitchSpaces(accepted, store: store)
    }

    // MARK: - Space Picker

    /// Asks for accessibility permission for a click action other than a
    /// left click, leaving the click-to-switch choice as it is.
    func requestAccessibility() {
        _ = accessibilityPermissionPrompt()
    }

    /// Switches to the Space chosen from the left-click picker menu.
    @objc func switchToPickedSpace(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? SpacePickerEntry else {
            return
        }
        guard Accessibility.canSwitchSpaces else {
            _ = accessibilityPermissionPrompt()
            return
        }
        // Fullscreen Spaces are addressed by their managed Space ID.
        if entry.targetSpace == nil {
            SpaceSwitcher.selectFullscreenSpace(entry.spaceID)
        } else {
            SpaceSwitcher.switchToSpace(id: entry.spaceID)
        }
    }

    /// Shows the accessibility permission alert and starts the request when
    /// the user continues. Returns whether they continued.
    static func showAccessibilityPermissionAlert() -> Bool {
        let alert = makeAccessibilityPermissionAlert(
            nightlyUpdates: AppEnvironment.shared.store.includeNightlyUpdates
        )
        guard alert.runActivatedModal() == .alertFirstButtonReturn else {
            return false
        }
        Accessibility.requestPermission {}
        return true
    }

    static func makeAccessibilityPermissionAlert(nightlyUpdates: Bool) -> NSAlert {
        let alert = NSAlert()
        alert.useAppIcon()
        alert.messageText = Localization.alertAccessibilityRequired
        alert.informativeText = Localization.alertAccessibilityDetail
        alert.alertStyle = .informational
        if let guide = AppInfo.permissionGuideURL(nightlyUpdates: nightlyUpdates) {
            let link = NSHostingView(rootView: Link(Localization.bannerSpaceControlGuide, destination: guide))
            link.setFrameSize(link.fittingSize)
            alert.accessoryView = link
        }
        let openSettings = SpaceControlPermission.current == .protectionOverride
        alert.addButton(withTitle: openSettings ? Localization.actionOpenSystemSettings : Localization.buttonContinue)
        alert.addButton(withTitle: Localization.buttonCancel)
        return alert
    }
}
