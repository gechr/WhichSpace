import AppKit
import Defaults
import XCTest
@testable import WhichSpace

// MARK: - Stub Confirm Action for Testing

/// A stub that records confirmation alerts and returns a predetermined result
final class StubConfirmAction: @unchecked Sendable {
    var shouldConfirm = true
    private(set) var alertsShown: [(message: String, detail: String, confirmTitle: String, isDestructive: Bool)] = []

    func callAsFunction(message: String, detail: String, confirmTitle: String, isDestructive: Bool) -> Bool {
        alertsShown.append((message, detail, confirmTitle, isDestructive))
        return shouldConfirm
    }

    func reset() {
        alertsShown = []
    }
}

// MARK: - Stub LaunchAtLogin for Testing

/// A stub launch-at-login provider for testing
final class StubLaunchAtLoginProvider: LaunchAtLoginProvider, @unchecked Sendable {
    var isEnabled = false
}

// MARK: - AppDelegate Actions Tests

/// Tests for AppDelegate menu action methods.
/// Uses stubbed dependencies to test actions without showing UI.
@MainActor
final class AppDelegateActionsTests: XCTestCase {
    private var store: DefaultsStore!
    private var testSuite: TestSuite!
    private var stub: CGSStub!
    private var appState: AppState!
    private var confirmStub: StubConfirmAction!
    private var launchAtLoginStub: StubLaunchAtLoginProvider!
    private var sut: AppDelegate!

    override func setUp() async throws {
        try await super.setUp()

        // Create per-test isolated store
        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
        store.horizontalScrollEnabled = true
        store.invertHorizontalScroll = false
        store.invertVerticalScroll = false
        store.verticalScrollEnabled = true

        stub = CGSStub()
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                    (id: 102, isFullscreen: false),
                    (id: 103, isFullscreen: false),
                ],
                activeSpaceID: 101
            ),
        ]

        appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        confirmStub = StubConfirmAction()
        launchAtLoginStub = StubLaunchAtLoginProvider()
        sut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub
        )
    }

    override func tearDown() async throws {
        sut.stopObservingAppState()
        sut = nil
        launchAtLoginStub = nil
        appState = nil
        confirmStub = nil
        stub = nil
        if let store, let testSuite {
            store.resetAll()
            TestSuiteFactory.destroySuite(testSuite)
        }
        store = nil
        testSuite = nil
        try await super.tearDown()
    }

    func testCancellingSettingsURLsPreservesBackupAndSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let backup = directory.appendingPathComponent("settings.json")
        store.showAllSpaces = true
        try BackupManager.export(to: backup, store: store, launchAtLogin: launchAtLoginStub)
        let original = try Data(contentsOf: backup)
        store.showAllSpaces = false

        confirmStub.shouldConfirm = false
        var openPanels = [Bool]()
        let cancel: @MainActor (NSSavePanel) -> URL? = { panel in
            openPanels.append(panel is NSOpenPanel)
            return nil
        }
        let delegate = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            chooseSettingsFile: cancel
        )
        for operation in ["import", "export"] {
            var request = try XCTUnwrap(URLComponents(string: "whichspace://settings/\(operation)"))
            request.queryItems = [URLQueryItem(name: "path", value: backup.path)]
            try delegate.application(NSApp, open: [XCTUnwrap(request.url)])
        }

        XCTAssertEqual(openPanels, [true])
        XCTAssertEqual(confirmStub.alertsShown.map(\.detail), [backup.path])
        XCTAssertEqual(confirmStub.alertsShown.first?.confirmTitle, Localization.buttonReplace)
        XCTAssertFalse(store.showAllSpaces)
        XCTAssertEqual(try Data(contentsOf: backup), original)
    }

    // MARK: - Helper Methods

    /// Waits for statusBarIconUpdateCount to change from the given value.
    /// Returns true if count changed, false if timeout was reached.
    private func waitForCountChange(
        from initialCount: Int,
        timeout: Duration = .milliseconds(100)
    ) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            if sut.statusBarIconUpdateCount != initialCount {
                return true
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return sut.statusBarIconUpdateCount != initialCount
    }

    private func makeOtherMouseUpEvent(location: CGPoint) throws -> NSEvent {
        let cgEvent = try XCTUnwrap(CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseUp,
            mouseCursorPosition: CGPoint(x: location.x, y: location.y),
            mouseButton: .center
        ))
        return try XCTUnwrap(NSEvent(cgEvent: cgEvent))
    }

    // MARK: - Click Event Tests

    func testNSEventIsRightClick_trueForRightMouseUp() {
        let event = NSEvent.mouseEvent(
            with: .rightMouseUp,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )

        XCTAssertTrue(event?.isRightClick ?? false)
    }

    func testNSEventIsRightClick_trueForControlClick() {
        let event = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: .zero,
            modifierFlags: .control,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )

        XCTAssertTrue(event?.isRightClick ?? false)
    }

    /// macOS 27 leaves modifiers out of status item clicks, so the app reads the
    /// keyboard itself, and so do these tests.
    private func skipWhileControlIsHeld() throws {
        try XCTSkipIf(NSEvent.modifierFlags.contains(.control), "Control is held down")
    }

    func testNSEventIsRightClick_falseForOptionClick() throws {
        try skipWhileControlIsHeld()
        let event = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: .zero,
            modifierFlags: .option,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )

        XCTAssertFalse(event?.isRightClick ?? true)
    }

    func testNSEventIsRightClick_falseForPlainLeftClick() throws {
        try skipWhileControlIsHeld()
        let event = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )

        XCTAssertFalse(event?.isRightClick ?? true)
    }

    // MARK: - Click Permission Tests

    func testSpaceSwipeGuidance_onlyShowsForUnconfiguredInstantSwitchingOnMacOS27() {
        XCTAssertTrue(AppDelegate.shouldShowSpaceSwipeGestureGuidance(
            requiresSetting: true,
            usesClassicSwitching: false,
            gestureEnabled: false
        ))
        XCTAssertFalse(AppDelegate.shouldShowSpaceSwipeGestureGuidance(
            requiresSetting: false,
            usesClassicSwitching: false,
            gestureEnabled: false
        ))
        XCTAssertFalse(AppDelegate.shouldShowSpaceSwipeGestureGuidance(
            requiresSetting: true,
            usesClassicSwitching: true,
            gestureEnabled: false
        ))
        XCTAssertFalse(AppDelegate.shouldShowSpaceSwipeGestureGuidance(
            requiresSetting: true,
            usesClassicSwitching: false,
            gestureEnabled: true
        ))
    }

    /// Answers a prompt with a fixed reply and counts how often it was asked.
    private final class StubPrompt {
        var answer: Bool
        private(set) var count = 0

        init(answer: Bool = true) {
            self.answer = answer
        }

        func callAsFunction() -> Bool {
            count += 1
            return answer
        }
    }

    private func makeDelegate(
        trusted: Bool,
        capability: Bool = true,
        prompt: StubPrompt = StubPrompt()
    ) -> AppDelegate {
        // Bound to locals first: a trailing closure here would bind to
        // `clickToSwitchPrompt`, the initializer's first closure parameter.
        let isProcessTrusted: () -> Bool = { trusted }
        let isCapabilityTrusted: () -> Bool = { capability }
        let clickToSwitchPrompt: @MainActor () -> Bool = { prompt() }
        return AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            clickToSwitchPrompt: clickToSwitchPrompt,
            launchAtLogin: launchAtLoginStub,
            isProcessTrusted: isProcessTrusted,
            isCapabilityTrusted: isCapabilityTrusted
        )
    }

    func testClickSwitchesSpaces_onlyWhenAClickWouldSwitchWithoutAsking() {
        store.showAllSpaces = true
        store.leftClickAction = .switchSpace
        store.clickToSwitchSpacesChoice = true
        XCTAssertTrue(makeDelegate(trusted: true).clickSwitchesSpaces)
        XCTAssertFalse(makeDelegate(trusted: false).clickSwitchesSpaces)
        XCTAssertFalse(
            makeDelegate(trusted: true, capability: false).clickSwitchesSpaces, "Permission was revoked while running"
        )

        store.clickToSwitchSpacesChoice = nil
        XCTAssertFalse(makeDelegate(trusted: true).clickSwitchesSpaces, "The first click asks instead")
        store.clickToSwitchSpacesChoice = false
        XCTAssertFalse(makeDelegate(trusted: true).clickSwitchesSpaces)

        store.clickToSwitchSpacesChoice = true
        store.leftClickAction = .showMenu
        XCTAssertFalse(makeDelegate(trusted: true).clickSwitchesSpaces)
        store.leftClickAction = .switchSpace
        store.showAllSpaces = false
        XCTAssertFalse(makeDelegate(trusted: true).clickSwitchesSpaces, "A single icon opens the picker")
    }

    func testResolveClickPermission_untrustedWithSettingOn_keepsSettingOnAndAsks() {
        store.clickToSwitchSpaces = true
        let prompt = StubPrompt()
        let localSut = makeDelegate(trusted: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .needsRequest)
        XCTAssertTrue(store.clickToSwitchSpaces, "The pref records intent even when the grant went away")
        XCTAssertEqual(prompt.count, 0)
    }

    func testResolveClickPermission_untrustedWithSettingUnset_turnOnLeadsToPermissionRequest() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: true)
        let localSut = makeDelegate(trusted: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .needsRequest, "Turning it on asks for permission next")
        XCTAssertTrue(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(prompt.count, 1)
    }

    func testResolveClickPermission_untrustedWithSettingUnset_keepOffSkipsPermissionRequest() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: false)
        let localSut = makeDelegate(trusted: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled, "A decline never asks for permission")
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled)
        XCTAssertEqual(prompt.count, 1)
    }

    func testResolveClickPermission_untrustedWithSettingOff_disablesWithoutAsking() throws {
        store.clickToSwitchSpaces = false
        let prompt = StubPrompt()
        let localSut = makeDelegate(trusted: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled)
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(prompt.count, 0)
    }

    func testResolveClickPermission_trustedWithSettingUnset_asksAndEnablesOnAccept() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: true)
        let localSut = makeDelegate(trusted: true, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .enabled, "The prompting click switches nothing")
        XCTAssertTrue(try XCTUnwrap(store.clickToSwitchSpacesChoice))

        XCTAssertEqual(localSut.resolveClickPermission(), .granted)
        XCTAssertEqual(prompt.count, 1, "An accepted prompt is not shown again")
    }

    func testResolveClickPermission_trustedWithSettingUnset_declineTurnsOffAndNeverAsksAgain() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: false)
        let localSut = makeDelegate(trusted: true, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled)
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))

        prompt.answer = true
        XCTAssertEqual(localSut.resolveClickPermission(), .disabled)
        XCTAssertEqual(prompt.count, 1, "A declined prompt is not shown again")
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))
    }

    func testResolveClickPermission_trustedWithSettingOff_keepsSettingOff() throws {
        store.clickToSwitchSpaces = false
        let prompt = StubPrompt()
        let localSut = makeDelegate(trusted: true, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled)
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice), "A click must not undo turning it off")
        XCTAssertEqual(prompt.count, 0)
    }

    func testResolveClickPermission_trustedWithSettingOn_grants() {
        store.clickToSwitchSpaces = true
        let prompt = StubPrompt()
        let localSut = makeDelegate(trusted: true, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .granted)
        XCTAssertTrue(store.clickToSwitchSpaces)
        XCTAssertEqual(prompt.count, 0)
    }

    func testResolveClickPermission_revokedWhileRunning_blocksWithoutTouchingSetting() throws {
        store.clickToSwitchSpaces = true
        let prompt = StubPrompt()
        let localSut = makeDelegate(trusted: true, capability: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .revoked)
        XCTAssertTrue(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(prompt.count, 0)
    }

    func testResolveClickPermission_revokedWithSettingUnset_asksBeforeRecovering() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: false)
        let localSut = makeDelegate(trusted: true, capability: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .disabled, "A decline skips the revocation recovery")
        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(prompt.count, 1)
    }

    func testResolveClickPermission_revokedWithSettingUnset_turnOnLeadsToRecovery() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: true)
        let localSut = makeDelegate(trusted: true, capability: false, prompt: prompt)

        XCTAssertEqual(localSut.resolveClickPermission(), .revoked)
        XCTAssertTrue(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(localSut.resolveClickPermission(), .revoked)
        XCTAssertEqual(prompt.count, 1)
    }

    // MARK: - Settings Links

    /// The updater never starts in a test, which is also the state a link
    /// finds when it launches the app.
    func testSettingsLinksWaitForUpdaterAndLatestWins() throws {
        let localSut = makeDelegate(trusted: true)
        let known = try XCTUnwrap(URL(string: "whichspace://settings/general"))
        let unknown = try XCTUnwrap(URL(string: "whichspace://settings/mouse?highlight=not-a-setting"))
        let malformed = try XCTUnwrap(URL(string: "whichspace://settings?highlight=not%20a%20setting"))

        localSut.application(NSApp, open: [unknown, known])
        XCTAssertEqual(localSut.pendingSettingsDestination, SettingsDestination(pane: .general))

        localSut.application(NSApp, open: [unknown, malformed])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(
            localSut.pendingSettingsDestination,
            SettingsDestination(pane: .mouse, missing: SettingRequirement())
        )
    }

    // MARK: - Accessibility Request

    func testPermissionGuideMatchesBundledAlertAndWebsite() throws {
        let alert = ActionHandler.makeAccessibilityPermissionAlert(nightlyUpdates: false)
        if #available(macOS 27.3, *) {
            let guide = try XCTUnwrap(AppInfo.permissionGuideURL(nightlyUpdates: false))
            XCTAssertEqual(guide, AppInfo.guideURL("permissions", for: AppInfo.version, nightlyUpdates: false))
            let root = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let guideFile = root.appending(path: "Website/content/permissions.md")
            XCTAssertTrue(FileManager.default.fileExists(atPath: guideFile.path))
            let link = try XCTUnwrap(alert.accessoryView)
            XCTAssertGreaterThan(link.frame.height, 0)
            XCTAssertEqual(alert.buttons.first?.title, Localization.actionOpenSystemSettings)
        } else {
            XCTAssertNil(AppInfo.permissionGuideURL(nightlyUpdates: false))
            XCTAssertNil(alert.accessoryView)
            XCTAssertEqual(alert.buttons.first?.title, Localization.buttonContinue)
        }
    }

    private func makeActionHandler(prompt: StubPrompt) -> ActionHandler {
        // Bound to a local first: a trailing closure here would bind to
        // `confirmAction`, the initializer's first closure parameter.
        let accessibilityPermissionPrompt: @MainActor () -> Bool = { prompt() }
        return ActionHandler(
            appState: appState,
            launchAtLogin: StubLaunchAtLoginProvider(),
            accessibilityPermissionPrompt: accessibilityPermissionPrompt
        )
    }

    func testRequestAccessibilityForClickToSwitch_continueTurnsItOn() throws {
        store.clickToSwitchSpacesChoice = nil
        let prompt = StubPrompt(answer: true)
        makeActionHandler(prompt: prompt).requestAccessibilityForClickToSwitch()

        XCTAssertTrue(try XCTUnwrap(store.clickToSwitchSpacesChoice))
        XCTAssertEqual(prompt.count, 1)
    }

    func testRequestAccessibilityForClickToSwitch_cancelTurnsItOff() throws {
        store.clickToSwitchSpacesChoice = nil
        makeActionHandler(prompt: StubPrompt(answer: false)).requestAccessibilityForClickToSwitch()

        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice))
    }

    func testRequestAccessibilityForClickToSwitch_cancelTurnsOffAnEarlierOn() throws {
        store.clickToSwitchSpaces = true
        makeActionHandler(prompt: StubPrompt(answer: false)).requestAccessibilityForClickToSwitch()

        XCTAssertFalse(try XCTUnwrap(store.clickToSwitchSpacesChoice), "Cancel is an opt-out")
    }

    func testHandleMiddleClickEvent_consumesMiddleClickInsideButtonAndSendsNotification() throws {
        var notifications: [String] = []
        let sender: (CFString) -> Void = { notifications.append($0 as String) }
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            missionControlNotificationSender: sender
        )
        let event = try makeOtherMouseUpEvent(location: CGPoint(x: 12, y: 12))
        let button = NSView(frame: NSRect(
            x: event.locationInWindow.x - 5,
            y: event.locationInWindow.y - 5,
            width: 10,
            height: 10
        ))

        let result = localSut.handleMiddleClickEvent(event, in: button)

        XCTAssertEqual(event.buttonNumber, 2)
        XCTAssertNil(result)
        XCTAssertEqual(notifications, ["com.apple.expose.awake"])
    }

    func testHandleMiddleClickEvent_ignoresMiddleClickOutsideButton() throws {
        var notificationCount = 0
        let sender: (CFString) -> Void = { _ in notificationCount += 1 }
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            missionControlNotificationSender: sender
        )
        let event = try makeOtherMouseUpEvent(location: CGPoint(x: 100, y: 100))
        let button = NSView(frame: NSRect(
            x: event.locationInWindow.x + 100,
            y: event.locationInWindow.y + 100,
            width: 10,
            height: 10
        ))

        let result = localSut.handleMiddleClickEvent(event, in: button)

        XCTAssertNotNil(result)
        XCTAssertEqual(notificationCount, 0)
    }

    /// What a click routed through `AppDelegate` asked for.
    private final class ClickRecorder {
        var notifications = 0
        var closed: [Int] = []
        var prompts = 0
    }

    /// A delegate whose Space-driving side effects are recorded rather than
    /// performed, with permission granted or missing.
    private func makeClickSut(
        trusted: Bool = true,
        canClose: Bool = true,
        recorder: ClickRecorder
    ) -> AppDelegate {
        AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            missionControlNotificationSender: { _ in recorder.notifications += 1 },
            isProcessTrusted: { trusted },
            isCapabilityTrusted: { trusted },
            closeSpaceAction: { recorder.closed.append($0) },
            canCloseSpace: { _ in canClose },
            accessibilityPermissionPrompt: {
                recorder.prompts += 1
                return false
            }
        )
    }

    /// Middle-clicks the centre of the slot for `spaceID`, or the icon's
    /// centre when it has no slot of its own.
    private func middleClickSlot(spaceID: Int, on sut: AppDelegate) throws -> NSEvent? {
        let layout = appState.statusBarLayout()
        let slot = layout.slots.first { $0.spaceID == spaceID }
        let targetX = slot.map { $0.startX + $0.width / 2 } ?? Layout.statusItemWidth / 2
        let event = try makeOtherMouseUpEvent(location: CGPoint(x: 400, y: 12))
        let button = NSView(frame: NSRect(
            x: event.locationInWindow.x - targetX,
            y: event.locationInWindow.y - 5,
            width: max(layout.totalWidth, Layout.statusItemWidth),
            height: 10
        ))
        return sut.handleMiddleClickEvent(event, in: button)
    }

    func testHandleMiddleClickEvent_closeSpaceClosesTheSpaceUnderThePointer() throws {
        store.middleClickAction = .closeSpace
        store.showAllSpaces = true
        XCTAssertTrue(appState.clicksSelectIndividualSpaces)
        let recorder = ClickRecorder()

        let result = try middleClickSlot(spaceID: 103, on: makeClickSut(recorder: recorder))

        XCTAssertNil(result)
        XCTAssertEqual(recorder.closed, [103])
        XCTAssertEqual(recorder.notifications, 0)
    }

    func testHandleMiddleClickEvent_closesNothingWhileTheIconsMove() throws {
        store.middleClickAction = .closeSpace
        store.showAllSpaces = true
        let recorder = ClickRecorder()
        let localSut = makeClickSut(recorder: recorder)

        // The icon under the pointer can still be that of another Space
        localSut.spacesSettle = .infinity
        XCTAssertNil(try middleClickSlot(spaceID: 103, on: localSut))
        XCTAssertEqual(recorder.closed, [])

        localSut.spacesSettle = 0
        XCTAssertNil(try middleClickSlot(spaceID: 103, on: localSut))
        XCTAssertEqual(recorder.closed, [103])
    }

    func testHandleMiddleClickEvent_ignoresAPressThatOutlivesTheAnimation() throws {
        store.middleClickAction = .closeSpace
        store.showAllSpaces = true
        let recorder = ClickRecorder()
        let localSut = makeClickSut(recorder: recorder)

        localSut.spacesSettle = .infinity
        localSut.trackPress(ofButton: 2)
        localSut.spacesSettle = 0
        // Another button going down says nothing about the one still held
        localSut.trackPress(ofButton: 1)
        localSut.trackPress(ofButton: 3)
        XCTAssertNil(try middleClickSlot(spaceID: 103, on: localSut))
        XCTAssertEqual(recorder.closed, [])

        // Only that press is dropped
        localSut.trackPress(ofButton: 2)
        XCTAssertNil(try middleClickSlot(spaceID: 103, on: localSut))
        XCTAssertEqual(recorder.closed, [103])
    }

    func testHandleMiddleClickEvent_missionControlIsTheDefault() throws {
        store.showAllSpaces = true
        let recorder = ClickRecorder()

        let result = try middleClickSlot(spaceID: 103, on: makeClickSut(recorder: recorder))

        XCTAssertEqual(store.middleClickAction, .missionControl)
        XCTAssertNil(result)
        XCTAssertEqual(recorder.closed, [])
        XCTAssertEqual(recorder.notifications, 1)
    }

    func testHandleMiddleClickEvent_closeSpaceWithoutPermissionAsksForIt() throws {
        store.middleClickAction = .closeSpace
        store.showAllSpaces = true
        let recorder = ClickRecorder()

        _ = try middleClickSlot(spaceID: 103, on: makeClickSut(trusted: false, recorder: recorder))

        XCTAssertEqual(recorder.prompts, 1)
        XCTAssertEqual(recorder.closed, [])
        XCTAssertEqual(recorder.notifications, 0)
    }

    func testHandleMiddleClickEvent_closeSpaceOnASingleIconClosesNothing() throws {
        store.middleClickAction = .closeSpace
        store.showAllSpaces = false
        XCTAssertFalse(appState.clicksSelectIndividualSpaces)
        let recorder = ClickRecorder()

        let result = try middleClickSlot(spaceID: 101, on: makeClickSut(recorder: recorder))

        // A single icon names no inactive Space, so the click closes nothing
        XCTAssertNil(result)
        XCTAssertEqual(recorder.closed, [])
        XCTAssertEqual(recorder.notifications, 0)
    }

    func testClickTargetsStatusItem_onlyFromTheStatusItemWindowOrNoWindow() {
        let statusWindow = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        let settingsWindow = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)

        XCTAssertTrue(AppDelegate.clickTargetsStatusItem(eventWindow: statusWindow, statusItemWindow: statusWindow))
        // Global monitor events carry no window
        XCTAssertTrue(AppDelegate.clickTargetsStatusItem(eventWindow: nil, statusItemWindow: statusWindow))
        XCTAssertFalse(AppDelegate.clickTargetsStatusItem(eventWindow: settingsWindow, statusItemWindow: statusWindow))
        XCTAssertFalse(AppDelegate.clickTargetsStatusItem(eventWindow: settingsWindow, statusItemWindow: nil))
    }

    func testHandleMiddleClickEvent_noneConsumesTheClickAndDoesNothing() throws {
        store.middleClickAction = .nothing
        store.showAllSpaces = true
        let recorder = ClickRecorder()

        let result = try middleClickSlot(spaceID: 103, on: makeClickSut(recorder: recorder))

        XCTAssertNil(result)
        XCTAssertEqual(recorder.closed, [])
        XCTAssertEqual(recorder.notifications, 0)
        XCTAssertEqual(recorder.prompts, 0)
    }

    func testHandleMiddleClickEvent_showMenuAimsCloseSpaceAtTheClickedSpace() throws {
        store.middleClickAction = .showMenu
        store.showAllSpaces = true
        let recorder = ClickRecorder()
        let localSut = makeClickSut(recorder: recorder)

        _ = try middleClickSlot(spaceID: 103, on: localSut)

        XCTAssertEqual(localSut.statusMenuSpaceItems.close.representedObject as? Int, 103)
        XCTAssertFalse(localSut.statusMenuSpaceItems.close.isHidden)
        XCTAssertNotNil(localSut.statusMenuSpaceItems.close.action)
        XCTAssertEqual(recorder.notifications, 0)
    }

    func testPrepareStatusMenuCloseSpaceItem_disabledWhenTheSpaceCannotClose() {
        let recorder = ClickRecorder()
        let refusing = makeClickSut(canClose: false, recorder: recorder)
        refusing.prepareStatusMenuCloseSpaceItem(spaceID: 103)
        XCTAssertTrue(refusing.statusMenuSpaceItems.close.isHidden)
        XCTAssertNil(refusing.statusMenuSpaceItems.close.action)

        let untrusted = makeClickSut(trusted: false, recorder: recorder)
        untrusted.prepareStatusMenuCloseSpaceItem(spaceID: 103)
        XCTAssertTrue(untrusted.statusMenuSpaceItems.close.isHidden)
        XCTAssertNil(untrusted.statusMenuSpaceItems.close.action)
    }

    func testPrepareStatusMenuCloseSpaceItem_disabledWhenPermissionWasRevoked() {
        let revoked = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            isProcessTrusted: { true },
            isCapabilityTrusted: { false },
            canCloseSpace: { _ in true }
        )

        revoked.prepareStatusMenuCloseSpaceItem(spaceID: 103)

        XCTAssertTrue(revoked.statusMenuSpaceItems.close.isHidden)
        XCTAssertNil(revoked.statusMenuSpaceItems.close.action)
    }

    func testPrepareStatusMenuCloseSpaceItem_hidesItsSeparatorWithIt() {
        final class Answer {
            var canClose = false
        }
        let answer = Answer()
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            isProcessTrusted: { true },
            isCapabilityTrusted: { true },
            canCloseSpace: { _ in answer.canClose }
        )
        let menu = MenuBuilder.buildMenu(
            target: NSObject(),
            labelField: SpaceLabelMenuField(),
            spaceItems: localSut.statusMenuSpaceItems
        )
        let separator = localSut.statusMenuSpaceItems.actionsSeparator
        XCTAssertIdentical(separator.menu, menu)

        localSut.prepareStatusMenuCloseSpaceItem(spaceID: 103)
        XCTAssertTrue(localSut.statusMenuSpaceItems.close.isHidden)
        XCTAssertTrue(separator.isHidden)

        answer.canClose = true
        localSut.prepareStatusMenuCloseSpaceItem(spaceID: 103)
        XCTAssertFalse(localSut.statusMenuSpaceItems.close.isHidden)
        XCTAssertFalse(separator.isHidden)
    }

    func testPrepareStatusMenuCloseSpaceItem_disabledWithoutAClickedSpace() {
        let localSut = makeClickSut(recorder: ClickRecorder())

        localSut.prepareStatusMenuCloseSpaceItem(spaceID: nil)

        XCTAssertTrue(localSut.statusMenuSpaceItems.close.isHidden)
        XCTAssertNil(localSut.statusMenuSpaceItems.close.action)
    }

    // MARK: - Hidden Spaces Tests

    /// Gives the Spaces the identities that hiding needs.
    private func identifySpaces() {
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                uuidSpaces: [(100, "A", false), (101, "B", false), (102, "C", false), (103, "D", false)],
                activeSpaceID: 101
            ),
        ]
        appState.forceSpaceUpdate()
        store.showAllSpaces = true
    }

    private func choose(_ item: NSMenuItem) throws {
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }

    func testHandleMiddleClickEvent_hideSpaceHidesTheSpaceUnderThePointer() throws {
        store.middleClickAction = .hideSpace
        identifySpaces()
        let recorder = ClickRecorder()

        // Hiding only changes the menu bar, so it needs no permission
        let result = try middleClickSlot(spaceID: 103, on: makeClickSut(trusted: false, recorder: recorder))

        XCTAssertNil(result)
        XCTAssertEqual(appState.hiddenSpaceIDs, [103])
        XCTAssertEqual(recorder.prompts, 0)
        XCTAssertEqual(recorder.closed, [])
    }

    func testHandleMiddleClickEvent_hideSpaceIgnoresTheActiveSpace() throws {
        store.middleClickAction = .hideSpace
        identifySpaces()

        _ = try middleClickSlot(spaceID: 101, on: makeClickSut(recorder: ClickRecorder()))

        XCTAssertEqual(appState.hiddenSpaceIDs, [])
    }

    func testStatusMenu_hidesASpaceAndShowsItAgain() throws {
        identifySpaces()
        let localSut = makeClickSut(trusted: false, recorder: ClickRecorder())
        let items = localSut.statusMenuSpaceItems

        localSut.prepareStatusMenuHideSpaceItems(spaceID: 103)
        XCTAssertFalse(items.visibility.isHidden)
        XCTAssertEqual(items.visibility.title, Localization.actionHideSpace)
        XCTAssertTrue(items.hidden.isHidden)
        XCTAssertFalse(items.actionsSeparator.isHidden)
        XCTAssertTrue(items.hiddenSeparator.isHidden)
        try choose(items.visibility)
        XCTAssertEqual(appState.hiddenSpaceIDs, [103])

        // The active Space can be hidden too
        localSut.prepareStatusMenuHideSpaceItems(spaceID: 101)
        XCTAssertFalse(items.visibility.isHidden)
        XCTAssertEqual(items.visibility.title, Localization.actionHideSpace)

        // A single icon names no Space, but the hidden one is listed
        localSut.prepareStatusMenuHideSpaceItems(spaceID: nil)
        XCTAssertTrue(items.visibility.isHidden)
        XCTAssertNil(items.visibility.action)
        XCTAssertFalse(items.hidden.isHidden)
        XCTAssertTrue(items.actionsSeparator.isHidden)
        XCTAssertFalse(items.hiddenSeparator.isHidden)
        let hidden = try XCTUnwrap(items.hidden.submenu)
        XCTAssertEqual(hidden.items.map(\.title), ["Desktop 4"])
        try choose(hidden.items[0])
        XCTAssertEqual(appState.hiddenSpaceIDs, [])
    }

    func testStatusMenu_showsAnActiveHiddenSpace() throws {
        identifySpaces()
        appState.hideSpace(103)
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                uuidSpaces: [(100, "A", false), (101, "B", false), (102, "C", false), (103, "D", false)],
                activeSpaceID: 103
            ),
        ]
        appState.forceSpaceUpdate()
        let localSut = makeClickSut(trusted: false, recorder: ClickRecorder())
        let item = localSut.statusMenuSpaceItems.visibility

        // A single icon offers no Show Space, so the submenu lists it instead
        localSut.prepareStatusMenuHideSpaceItems(spaceID: nil)
        XCTAssertTrue(item.isHidden)
        XCTAssertEqual(localSut.statusMenuSpaceItems.hidden.submenu?.items.map(\.title), ["Desktop 4"])

        localSut.prepareStatusMenuHideSpaceItems(spaceID: 103)
        XCTAssertEqual(item.title, Localization.actionShowSpace)
        XCTAssertFalse(item.isHidden)
        // Show Space already covers the only hidden Space
        XCTAssertTrue(localSut.statusMenuSpaceItems.hidden.isHidden)

        // The submenu lists the others, and every one from another icon
        appState.hideSpace(100)
        localSut.prepareStatusMenuHideSpaceItems(spaceID: 103)
        XCTAssertFalse(localSut.statusMenuSpaceItems.hidden.isHidden)
        XCTAssertEqual(localSut.statusMenuSpaceItems.hidden.submenu?.items.map(\.title), ["Desktop 1"])
        localSut.prepareStatusMenuHideSpaceItems(spaceID: 101)
        XCTAssertEqual(
            localSut.statusMenuSpaceItems.hidden.submenu?.items.prefix(2).map(\.title), ["Desktop 1", "Desktop 4"]
        )
        appState.showSpace(100)
        localSut.prepareStatusMenuHideSpaceItems(spaceID: 103)
        try choose(item)
        XCTAssertEqual(appState.hiddenSpaceIDs, [])

        localSut.prepareStatusMenuHideSpaceItems(spaceID: 103)
        XCTAssertEqual(item.title, Localization.actionHideSpace)
    }

    func testStatusMenu_offersNothingForALoneSpace() {
        store.showAllSpaces = true
        for hidden: Set<String> in [[], ["A"]] {
            store.hiddenSpaces = hidden
            stub.displays = [
                CGSStub.makeDisplay(displayID: "Main", uuidSpaces: [(100, "A", false)], activeSpaceID: 100),
            ]
            appState.forceSpaceUpdate()
            let localSut = makeClickSut(recorder: ClickRecorder())
            localSut.prepareStatusMenuHideSpaceItems(spaceID: 100)

            XCTAssertTrue(localSut.statusMenuSpaceItems.visibility.isHidden)
            XCTAssertNil(localSut.statusMenuSpaceItems.visibility.action)
            XCTAssertTrue(localSut.statusMenuSpaceItems.hidden.isHidden)
        }
    }

    func testStatusMenu_showAllShowsEveryHiddenSpace() throws {
        identifySpaces()
        appState.hideSpace(100)
        appState.hideSpace(103)
        let localSut = makeClickSut(recorder: ClickRecorder())

        localSut.prepareStatusMenuHideSpaceItems(spaceID: nil)

        let hidden = try XCTUnwrap(localSut.statusMenuSpaceItems.hidden.submenu)
        XCTAssertEqual(hidden.items.map(\.title), ["Desktop 1", "Desktop 4", "", Localization.actionShowAll])
        XCTAssertTrue(hidden.items[2].isSeparatorItem)
        try choose(hidden.items[3])
        XCTAssertEqual(appState.hiddenSpaceIDs, [])
    }

    func testHandleScrollEvent_skipsHiddenSpaces() throws {
        identifySpaces()
        appState.hideSpace(102)
        var skipped: [Set<Int>] = []
        let localSut = makeScrollSut { (_: Bool, _: Bool, skipping: Set<Int>) in
            skipped.append(skipping)
            return true
        }
        let event = try makeScrollEvent(deltaY: 1, precise: false)

        _ = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertEqual(skipped, [[102]])
    }

    // MARK: - Scroll Event Tests

    private func makeScrollEvent(
        deltaY: Int32,
        deltaX: Int32 = 0,
        precise: Bool,
        momentum: Bool = false,
        phase: Int64? = nil,
        timestamp: TimeInterval = 0
    ) throws -> NSEvent {
        let cgEvent = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil,
            units: precise ? .pixel : .line,
            wheelCount: 2,
            wheel1: deltaY,
            wheel2: deltaX,
            wheel3: 0
        ))
        cgEvent.location = CGPoint(x: 12, y: 12)
        cgEvent.flags = []
        cgEvent.timestamp = CGEventTimestamp(timestamp * 1_000_000_000)
        if momentum {
            cgEvent.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        }
        if let phase {
            cgEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        }
        return try XCTUnwrap(NSEvent(cgEvent: cgEvent))
    }

    private func buttonContaining(_ event: NSEvent) -> NSView {
        NSView(frame: NSRect(
            x: event.locationInWindow.x - 5,
            y: event.locationInWindow.y - 5,
            width: 10,
            height: 10
        ))
    }

    private func makeScrollSut(recording switches: @escaping (Bool) -> Void) -> AppDelegate {
        makeScrollSut { goRight, _, _ in
            switches(goRight)
            return true
        }
    }

    private func makeScrollSut(recording switches: @escaping (Bool, Bool, Set<Int>) -> Bool) -> AppDelegate {
        AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            relativeSpaceSwitchAction: switches
        )
    }

    func testHandleScrollEvent_ignoresScrollOutsideButton() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: -1, precise: false)
        let button = NSView(frame: NSRect(
            x: event.locationInWindow.x + 100,
            y: event.locationInWindow.y + 100,
            width: 10,
            height: 10
        ))

        let result = localSut.handleScrollEvent(event, in: button)

        XCTAssertNotNil(result)
        XCTAssertEqual(switches, [])
    }

    func testHandleScrollEvent_ignoredWhenBothAxesDisabled() throws {
        store.verticalScrollEnabled = false
        store.horizontalScrollEnabled = false
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: -1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNotNil(result)
        XCTAssertEqual(switches, [])
    }

    func testHandleScrollEvent_wheelNotchDownSwitchesToPreviousSpace() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: -1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [false])
    }

    func testHandleScrollEvent_wheelNotchUpSwitchesToNextSpace() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: 1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [true])
    }

    func testHandleScrollEvent_preciseDeltasAccumulateToThreshold() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }

        // Two 20-point deltas stay below the 50-point threshold; the third crosses it
        for _ in 0 ..< 2 {
            let event = try makeScrollEvent(deltaY: -20, precise: true)
            XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))
            XCTAssertEqual(switches, [])
        }
        let event = try makeScrollEvent(deltaY: -20, precise: true)
        XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))

        XCTAssertEqual(switches, [false])
    }

    func testHandleScrollEvent_sensitivityScalesThreshold() throws {
        store.scrollSensitivity = 200.0
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        // At 200% sensitivity the threshold halves to 25 points, so 30 crosses it
        let event = try makeScrollEvent(deltaY: 30, precise: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [true])
    }

    func testHandleScrollEvent_horizontalScrollLeftSwitchesToNextSpace() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        // Fingers left = negative deltaX = Space on the right, matching the system swipe
        let event = try makeScrollEvent(deltaY: 0, deltaX: -60, precise: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [true])
    }

    func testHandleScrollEvent_horizontalDominatesWhenLargerThanVertical() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: -10, deltaX: 60, precise: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [false])
    }

    func testHandleScrollEvent_horizontalIgnoredWhenDisabled() throws {
        store.horizontalScrollEnabled = false
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: 0, deltaX: -60, precise: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [])
    }

    func testHandleScrollEvent_invertVerticalScrollFlipsMapping() throws {
        store.invertVerticalScroll = true
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: 1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [false])
    }

    func testHandleScrollEvent_invertHorizontalScrollFlipsMapping() throws {
        store.invertHorizontalScroll = true
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: 0, deltaX: -60, precise: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [false])
    }

    func testHandleScrollEvent_cooldownLimitsSwitchRate() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }

        // Second notch arrives within the cooldown and is swallowed;
        // a third, well after it, switches again
        for (timestamp, expected) in [(0.0, [true]), (0.1, [true]), (10.0, [true, true])] {
            let event = try makeScrollEvent(deltaY: 1, precise: false, timestamp: timestamp)
            XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))
            XCTAssertEqual(switches, expected)
        }
    }

    func testHandleScrollEvent_forwardsWrapAroundPreference() throws {
        store.scrollWrapAround = true
        var wraps: [Bool] = []
        let localSut = makeScrollSut { (_: Bool, wrap: Bool, _: Set<Int>) in
            wraps.append(wrap)
            return true
        }
        let event = try makeScrollEvent(deltaY: 1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(wraps, [true])
    }

    func testHandleScrollEvent_wrapAroundDisabledByDefault() throws {
        var wraps: [Bool] = []
        let localSut = makeScrollSut { (_: Bool, wrap: Bool, _: Set<Int>) in
            wraps.append(wrap)
            return true
        }
        let event = try makeScrollEvent(deltaY: 1, precise: false)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(wraps, [false])
    }

    func testHandleScrollEvent_momentumEventsConsumedWithoutSwitching() throws {
        var switches: [Bool] = []
        let localSut = makeScrollSut { switches.append($0) }
        let event = try makeScrollEvent(deltaY: -100, precise: true, momentum: true)

        let result = localSut.handleScrollEvent(event, in: buttonContaining(event))

        XCTAssertNil(result)
        XCTAssertEqual(switches, [])
    }

    func testHandleScrollEvent_directGesturePlaysHapticEvenWithoutPreciseDeltas() throws {
        store.scrollHapticFeedback = true
        store.scrollHapticIntensity = 6
        var hapticIntensities: [Int] = []
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            relativeSpaceSwitchAction: { _, _, _ in true },
            scrollHapticAction: { hapticIntensities.append($0) }
        )
        let event = try makeScrollEvent(deltaY: 1, precise: false, phase: 2)

        XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))

        XCTAssertEqual(hapticIntensities, [6])
    }

    func testHandleScrollEvent_noHapticWhenSwitchDoesNotHappen() throws {
        store.scrollHapticFeedback = true
        store.scrollHapticIntensity = 6
        var hapticCount = 0
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            relativeSpaceSwitchAction: { _, _, _ in false },
            scrollHapticAction: { _ in hapticCount += 1 }
        )
        let event = try makeScrollEvent(deltaY: 1, precise: false, phase: 2)

        XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))

        XCTAssertEqual(hapticCount, 0)
    }

    func testHandleScrollEvent_preciseScrollWithoutGesturePhaseDoesNotPlayHaptic() throws {
        store.scrollHapticFeedback = true
        var hapticCount = 0
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            relativeSpaceSwitchAction: { _, _, _ in true },
            scrollHapticAction: { _ in hapticCount += 1 }
        )
        let event = try makeScrollEvent(deltaY: 60, precise: true)

        XCTAssertNil(localSut.handleScrollEvent(event, in: buttonContaining(event)))

        XCTAssertEqual(hapticCount, 0)
    }

    // MARK: - Size Scale Tests

    func testSizeScale_defaultValue() {
        XCTAssertEqual(Layout.defaultSizeScale, 100.0, "Default size scale should be 100")
    }

    func testSizeScale_range() {
        XCTAssertEqual(Layout.sizeScaleRange.lowerBound, 60.0, "Size scale lower bound should be 60")
        XCTAssertEqual(Layout.sizeScaleRange.upperBound, 120.0, "Size scale upper bound should be 120")
    }

    func testSizeScale_canBeModified() {
        store.sizeScale = 85.0
        XCTAssertEqual(store.sizeScale, 85.0)

        store.sizeScale = 115.0
        XCTAssertEqual(store.sizeScale, 115.0)
    }

    // MARK: - Space Preferences Edge Cases

    func testSpacePreferences_handleSpaceZero() {
        // Space 0 typically means "unknown space"
        SpacePreferences.setColors(SpaceColors(foreground: .red, background: .blue), forSpace: 0, store: store)

        // Should still work (storage allows it)
        let colors = SpacePreferences.colors(forSpace: 0, store: store)
        XCTAssertNotNil(colors)
    }

    func testSpacePreferences_handleLargeSpaceNumbers() {
        let largeSpace = 100

        SpacePreferences.setIconStyle(.hexagonOutline, forSpace: largeSpace, store: store)

        XCTAssertEqual(SpacePreferences.iconStyle(forSpace: largeSpace, store: store), .hexagonOutline)
    }

    func testSpacePreferences_handleNegativeSpaceNumbers() {
        let negativeSpace = -1

        SpacePreferences.setIconStyle(.circle, forSpace: negativeSpace, store: store)

        XCTAssertEqual(SpacePreferences.iconStyle(forSpace: negativeSpace, store: store), .circle)
    }

    // MARK: - Observer/Task Lifecycle Tests

    func testShrinkObservationFollowsPreference() async throws {
        sut.startObservingPreferences()
        XCTAssertNil(appState.onSnapshotDidChange)
        XCTAssertNil(sut.pendingEvictionCheck)

        store.shrinkIconToFit = true
        let enabledDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while appState.onSnapshotDidChange == nil, ContinuousClock.now < enabledDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let onChange = try XCTUnwrap(appState.onSnapshotDidChange)
        onChange()
        let pending = try XCTUnwrap(sut.pendingEvictionCheck)
        appState.shrinkLevel = .small

        store.shrinkIconToFit = false
        let disabledDeadline = ContinuousClock.now.advanced(by: .seconds(2))
        while appState.onSnapshotDidChange != nil, ContinuousClock.now < disabledDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(appState.onSnapshotDidChange)
        XCTAssertTrue(pending.isCancelled)
        XCTAssertNil(sut.pendingEvictionCheck)
        XCTAssertEqual(appState.shrinkLevel, .full)
    }

    func testUnchangedRefreshes_preservePendingEvictionCheck() async throws {
        store.shrinkIconToFit = true
        sut.scheduleEvictionCheck()
        let firstCheck = try XCTUnwrap(sut.pendingEvictionCheck)

        // Sustained no-op refreshes must let the original settling check run.
        for _ in 0 ..< 10 {
            sut.scheduleEvictionCheck(afterLayoutChange: false)
            XCTAssertFalse(firstCheck.isCancelled)
            try await Task.sleep(for: .milliseconds(20))
        }
        await firstCheck.value
        XCTAssertNil(sut.pendingEvictionCheck)
    }

    func testStartObservingAppState_createsObservationTask() {
        XCTAssertNil(sut.observationTask, "Task should not exist before starting observation")

        sut.startObservingAppState()

        XCTAssertNotNil(sut.observationTask, "Task should exist after starting observation")
    }

    func testStopObservingAppState_cancelsTask() {
        sut.startObservingAppState()
        XCTAssertNotNil(sut.observationTask)

        sut.stopObservingAppState()

        XCTAssertNil(sut.observationTask, "Task should be nil after stopping observation")
    }

    func testObservationTask_isCancelledOnStop() {
        sut.startObservingAppState()
        let task = sut.observationTask
        XCTAssertNotNil(task)

        sut.stopObservingAppState()

        // Task.cancel() is synchronous, so the task is immediately marked cancelled
        XCTAssertTrue(task?.isCancelled ?? false, "Task should be cancelled after stopping observation")
    }

    func testObservation_updatesStatusBarIconOnAppStateChange() async {
        sut.startObservingAppState()
        let initialCount = sut.statusBarIconUpdateCount

        // Brief yield to let observation loop register its first tracking
        await Task.yield()

        // Trigger an app state change
        appState.setSpaceState(labels: ["1", "2", "3"], currentSpace: 3, currentLabel: "3")

        // Wait for the observation callback to fire
        let didChange = await waitForCountChange(from: initialCount)

        // The observation task should have triggered updateStatusBarIcon
        XCTAssertTrue(didChange, "status bar update count should change after appState mutation")
        XCTAssertGreaterThan(
            sut.statusBarIconUpdateCount,
            initialCount,
            "updateStatusBarIcon should be called when appState changes"
        )
    }

    func testRedrawHighlight_afterSpacesClose_leavesNoEmptyWidth() throws {
        store.showAllSpaces = true
        sut.statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(sut.statusBarItem)
            sut.statusBarItem = nil
        }
        appState.setSpaceState(labels: ["1", "2", "3", "4"], currentSpace: 1, currentLabel: "1")
        sut.updateStatusBarIcon()
        let fullWidth = sut.statusBarItem.length

        // The pointer moves before the refresh for the new Spaces arrives
        appState.setSpaceState(labels: ["1", "2"], currentSpace: 1, currentLabel: "1")
        sut.redrawHighlight()
        sut.updateStatusBarIcon()

        let image = try XCTUnwrap(sut.statusBarItem.button?.image)
        XCTAssertLessThan(image.size.width, fullWidth)
        XCTAssertEqual(sut.statusBarItem.length, image.size.width)
    }

    func testStopObservingAppState_stopsObservationLoop() async {
        sut.startObservingAppState()
        XCTAssertNotNil(sut.observationTask, "Task should exist after starting")

        // Brief yield to let observation loop register its first tracking
        await Task.yield()

        // Stop observation
        sut.stopObservingAppState()
        XCTAssertNil(sut.observationTask, "Task should be nil after stopping")

        // Trigger a change - the previously-registered onChange callback may still fire
        let countBeforeFirstChange = sut.statusBarIconUpdateCount
        appState.setSpaceState(labels: ["1", "2"], currentSpace: 1, currentLabel: "1")

        // Wait for any pending callback (poll until count changes or timeout)
        _ = await waitForCountChange(from: countBeforeFirstChange)

        // Record count (may or may not have incremented from pending callback)
        let countAfterFirstChange = sut.statusBarIconUpdateCount

        // Trigger another change - this should NOT trigger any callback
        // because the loop is stopped and no new observation was registered
        appState.setSpaceState(labels: ["1", "2", "3"], currentSpace: 2, currentLabel: "2")

        // Poll to verify count does NOT change (should timeout with count unchanged)
        let countChanged = await waitForCountChange(from: countAfterFirstChange)

        // Count should be stable - no new callbacks registered after loop stopped
        XCTAssertFalse(
            countChanged,
            "Count should stabilize after observation loop stops (first change may fire pending callback, second should not)"
        )
        XCTAssertEqual(
            sut.statusBarIconUpdateCount,
            countAfterFirstChange,
            "statusBarIconUpdateCount should remain unchanged after second state change"
        )

        // Task should still be nil
        XCTAssertNil(sut.observationTask, "Task should remain nil after changes")
    }

    func testTearDown_cancelsObservationTask_preventingLeaks() {
        // Create a new delegate and start observation
        let localStub = CGSStub()
        localStub.activeDisplayIdentifier = "Main"
        localStub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: [(id: 100, isFullscreen: false)], activeSpaceID: 100),
        ]
        let localAppState = AppState(displaySpaceProvider: localStub, skipObservers: true, store: store)
        let localDelegate = AppDelegate(
            appState: localAppState,
            confirmAction: StubConfirmAction().callAsFunction,
            launchAtLogin: StubLaunchAtLoginProvider()
        )

        localDelegate.startObservingAppState()
        XCTAssertNotNil(localDelegate.observationTask, "Task should be running")

        // Simulate tearDown
        localDelegate.stopObservingAppState()

        XCTAssertNil(localDelegate.observationTask, "Task should be nil after cleanup")
    }

    // MARK: - Preference Observation

    func testExternalNonIconKeyWriteInvalidatesMemoCache() async throws {
        sut.startObservingPreferences()
        defer { sut.stopObservingPreferences() }

        // Prime the memo cache with the current value
        XCTAssertEqual(store.scrollSensitivity, Layout.defaultScrollSensitivity)

        // External writes bypassing the store's subscript (e.g. `defaults write`).
        // Each retry writes a new value: the observation stream subscribes
        // asynchronously, so an early write can land before the observer
        // exists, and rewriting an unchanged value emits no KVO event
        let key = store.keyFor(KeySpecs.scrollSensitivity)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var external = Layout.defaultScrollSensitivity
        while store.scrollSensitivity == Layout.defaultScrollSensitivity, ContinuousClock.now < deadline {
            external += 1
            Defaults[key] = external
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(store.scrollSensitivity, external)
    }

    func testPreservingSystemSpaceNumbersRebuildsSnapshot() async throws {
        stub.activeDisplayIdentifier = "DisplayB"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "DisplayB",
                spaces: [(id: 200, isFullscreen: false), (id: 201, isFullscreen: false)],
                activeSpaceID: 200
            ),
            CGSStub.makeDisplay(
                displayID: "DisplayA",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        stub.displayBoundsMap = [
            "DisplayA": CGRect(x: 0, y: 0, width: 1728, height: 1117),
            "DisplayB": CGRect(x: 1728, y: 0, width: 2560, height: 1440),
        ]
        // The physical order only takes effect while every display is shown
        store.showAllDisplays = true
        store.displayOrder = .physical
        store.preserveSystemSpaceNumbers = false
        appState.forceSpaceUpdate()
        XCTAssertEqual(appState.allDisplaysSpaceInfo.map(\.globalStartIndex), [1, 4])

        sut.startObservingPreferences()
        defer { sut.stopObservingPreferences() }

        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while appState.allDisplaysSpaceInfo.map(\.globalStartIndex) != [3, 1], ContinuousClock.now < deadline {
            store.preserveSystemSpaceNumbers = false
            try await Task.sleep(for: .milliseconds(25))
            store.preserveSystemSpaceNumbers = true
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(appState.allDisplaysSpaceInfo.map(\.globalStartIndex), [3, 1])
    }

    func testPaddingEditWhileShrunkReturnsIconToFullSize() async throws {
        sut.startObservingPreferences()
        defer { sut.stopObservingPreferences() }
        appState.shrinkLevel = .compact

        // Written through the store, as every edit in Settings is: the memo
        // and the icon cache counter both move before the observer runs, so
        // the reset cannot depend on reading a width from either
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var padding = store.paddingScale
        while appState.shrinkLevel != .full, ContinuousClock.now < deadline {
            padding += 1
            store.paddingScale = padding
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(appState.shrinkLevel, .full)
    }

    func testColorEditWhileShrunkLeavesTheIconShrunk() async throws {
        sut.startObservingPreferences()
        defer { sut.stopObservingPreferences() }
        appState.shrinkLevel = .compact

        // Growing back reflows every icon to the left of ours, which a repaint
        // has not earned
        store.spaceColors = [1: SpaceColors(foreground: .red, background: .blue)]
        try await Task.sleep(for: .milliseconds(250))

        XCTAssertEqual(appState.shrinkLevel, .compact)
    }

    // MARK: - Settings Reset

    func testResetAllSettings_restoresDefaultsAndTurnsOffLaunchAtLogin() {
        store.showAllSpaces = true
        store.sizeScale = Layout.defaultSizeScale + 25
        SpacePreferences.setLabel("Work", forSpace: 1, store: store)
        launchAtLoginStub.isEnabled = true
        confirmStub.shouldConfirm = true

        sut.actionHandler.resetAllSettings()

        XCTAssertFalse(store.showAllSpaces)
        XCTAssertEqual(store.sizeScale, Layout.defaultSizeScale)
        XCTAssertTrue(store.spaceLabels.isEmpty)
        XCTAssertFalse(launchAtLoginStub.isEnabled)
        XCTAssertEqual(confirmStub.alertsShown.count, 1)
        XCTAssertTrue(confirmStub.alertsShown[0].isDestructive)
    }

    func testResetAllSettings_declinedLeavesEverythingAlone() {
        store.showAllSpaces = true
        launchAtLoginStub.isEnabled = true
        confirmStub.shouldConfirm = false

        sut.actionHandler.resetAllSettings()

        XCTAssertTrue(store.showAllSpaces)
        XCTAssertTrue(launchAtLoginStub.isEnabled)
    }

    /// The default reset action is a no-op precisely so these tests cannot
    /// wipe the developer's recorded hotkeys; the spy proves the seam fires
    /// only on a confirmed reset.
    func testResetAllSettings_invokesInjectedHotkeyReset() {
        var resetCount = 0
        // Bound to a local first: a trailing closure here would bind to
        // `missionControlNotificationSender`, the initializer's first
        // closure parameter.
        let resetHotkeysAction: () -> Void = { resetCount += 1 }
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            resetHotkeysAction: resetHotkeysAction
        )
        defer {
            localSut.stopObservingAppState()
        }

        confirmStub.shouldConfirm = false
        localSut.actionHandler.resetAllSettings()
        XCTAssertEqual(resetCount, 0)

        confirmStub.shouldConfirm = true
        localSut.actionHandler.resetAllSettings()
        XCTAssertEqual(resetCount, 1)
    }

    /// The injected spy keeps the test off Sparkle's real SU* defaults, the
    /// same way the hotkey seam above protects recorded hotkeys.
    func testResetAllSettings_invokesInjectedUpdaterSettingsReset() {
        var resetCount = 0
        let resetUpdaterSettingsAction: () -> Void = { resetCount += 1 }
        let localSut = AppDelegate(
            appState: appState,
            confirmAction: confirmStub.callAsFunction,
            launchAtLogin: launchAtLoginStub,
            resetUpdaterSettingsAction: resetUpdaterSettingsAction
        )
        defer {
            localSut.stopObservingAppState()
        }

        confirmStub.shouldConfirm = false
        localSut.actionHandler.resetAllSettings()
        XCTAssertEqual(resetCount, 0)

        confirmStub.shouldConfirm = true
        localSut.actionHandler.resetAllSettings()
        XCTAssertEqual(resetCount, 1)
    }
}
