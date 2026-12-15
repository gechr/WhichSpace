import AppKit
import os.log

// MARK: - Backends

/// Private mechanisms for moving a window to another Space, newest first.
enum WindowMoveBackend: CaseIterable {
    case bridged
    case managedSpace
    case compatID
}

/// Abstracts the private move APIs and the membership read used to confirm
/// them, so tests never touch the window server.
protocol WindowMoving: Sendable {
    func isAvailable(_ backend: WindowMoveBackend) -> Bool
    func perform(_ backend: WindowMoveBackend, windowID: CGWindowID, spaceID: Int) -> Bool
    func spaceIDs(forWindow windowID: CGWindowID) -> [Int]
}

struct SkyLightWindowMover: WindowMoving {
    func isAvailable(_ backend: WindowMoveBackend) -> Bool {
        switch backend {
        case .bridged:
            WSMoveBridgedIsAvailable()
        case .managedSpace:
            WSMoveManagedSpaceIsAvailable()
        case .compatID:
            WSMoveCompatIDIsAvailable()
        }
    }

    func perform(_ backend: WindowMoveBackend, windowID: CGWindowID, spaceID: Int) -> Bool {
        let space = UInt64(spaceID)
        switch backend {
        case .bridged:
            return WSMoveBridged(windowID, space)
        case .managedSpace:
            return WSMoveManagedSpace(_CGSDefaultConnection(), windowID, space)
        case .compatID:
            return WSMoveCompatID(_CGSDefaultConnection(), windowID, space)
        }
    }

    func spaceIDs(forWindow windowID: CGWindowID) -> [Int] {
        // Selector 0x7 = all spaces the window is on
        guard let result = SLSCopySpacesForWindows(_CGSDefaultConnection(), 0x7, [Int(windowID)] as CFArray) else {
            return []
        }
        return result.takeRetainedValue() as? [Int] ?? []
    }
}

// MARK: - Window Raising

/// Abstracts the Accessibility raise used after a move, so tests never message
/// another process's AX server.
protocol WindowRaising: Sendable {
    @discardableResult
    func raise(_ window: FrontWindow) -> Bool
}

/// Attempts to make a moved window frontmost on its new Space. The private
/// moves change Space membership but not z-order, so without a raise an
/// incumbent window on the target Space would keep focus over the arrival.
/// Cross-Space AX behavior is empirical rather than documented, hence the
/// attempt is best-effort.
struct AXWindowRaiser: WindowRaising {
    /// Cap on each AX round-trip. The calls message the owning process
    /// synchronously from the main actor, so a hung app must not stall
    /// WhichSpace for a nicety.
    private static let messagingTimeout: Float = 0.25

    @discardableResult
    func raise(_ window: FrontWindow) -> Bool {
        let application = AXUIElementCreateApplication(window.ownerPID)
        // The timeout binds to the exact element it is set on, not to elements
        // derived from it, so each element gets its own
        AXUIElementSetMessagingTimeout(application, Self.messagingTimeout)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else {
            return false
        }

        for element in windows {
            var windowID = CGWindowID(0)
            guard _AXUIElementGetWindow(element, &windowID) == .success, windowID == window.id else {
                continue
            }
            AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
            // Main marks which window a later activation should focus; the
            // raise is what reorders, so only its result counts
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            return AXUIElementPerformAction(element, kAXRaiseAction as CFString) == .success
        }
        return false
    }
}

// MARK: - Front Window

struct FrontWindow: Equatable {
    let id: CGWindowID
    let ownerPID: pid_t
}

protocol FrontWindowLocating: Sendable {
    func frontWindows(fallbackPID: pid_t?) -> [FrontWindow]
}

/// Identifies the window to move from the window list rather than through
/// Accessibility, so moving a window needs no permission of its own. When the
/// Accessibility permission happens to be granted it is additionally used to
/// tell which of the preferred application's windows has input focus.
struct SystemFrontWindowLocator: FrontWindowLocating {
    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "WindowMove")

    private static let windowManagerBundleID = "com.apple.WindowManager"

    /// Cap on the AX round-trip, which messages the owning process
    /// synchronously from the main actor
    private static let messagingTimeout: Float = 0.25

    func frontWindows(fallbackPID: pid_t?) -> [FrontWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownerPIDs = Set(windowList.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
        let windowManagerPIDs = ownerPIDs.filter {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == Self.windowManagerBundleID
        }
        let workspacePID: pid_t? = NSWorkspace.shared.frontmostApplication.flatMap { application in
            guard application.processIdentifier != ownPID,
                  application.bundleIdentifier != Self.windowManagerBundleID
            else {
                return nil
            }
            return application.processIdentifier
        }
        let preferredPID = workspacePID ?? fallbackPID
        let focusedWindowID = preferredPID.flatMap(Self.focusedWindowID(ofApplication:))
        if let preferredPID {
            // The preferred PID's origin and the focused window separate "AX
            // named the wrong sibling" from "AX failed and WindowServer order
            // won" when a move picks unexpectedly
            Self.logger.info("""
            focus: preferred pid=\(preferredPID) \
            source=\(workspacePID != nil ? "frontmost" : "fallback", privacy: .public) \
            wid=\(focusedWindowID ?? 0)
            """)
        }

        return Self.resolve(
            windowList: windowList,
            preferredPID: preferredPID,
            focusedWindowID: focusedWindowID,
            excluding: windowManagerPIDs.union([ownPID])
        )
    }

    /// The window with input focus in the given application, resolved through
    /// Accessibility. The window list only carries WindowServer z-order, which
    /// can disagree with input focus when one application owns several
    /// windows, so this is the only reliable disambiguator. Without the
    /// Accessibility permission the WindowServer order stands. The logged AX
    /// error codes separate a dead element (-25202) from an unresponsive
    /// application (-25204), which point at different failures when a move
    /// picks the wrong window.
    private static func focusedWindowID(ofApplication pid: pid_t) -> CGWindowID? {
        guard Accessibility.canControlApplication(pid) else {
            return nil
        }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var value: CFTypeRef?
        let focusResult = AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value)
        guard focusResult == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            logger.info("focus: pid=\(pid) focused-window lookup failed error=\(focusResult.rawValue)")
            return nil
        }
        let element = value as! AXUIElement
        // The timeout binds to the exact element it is set on, so the derived
        // focused-window element needs its own
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let window = resolvingSheet(element) else {
            logger.info("focus: pid=\(pid) focused sheet did not resolve to a window")
            return nil
        }
        var windowID = CGWindowID(0)
        let windowResult = _AXUIElementGetWindow(window, &windowID)
        guard windowResult == .success, windowID != kCGNullWindowID else {
            logger.info("focus: pid=\(pid) window id lookup failed error=\(windowResult.rawValue) wid=\(windowID)")
            return nil
        }
        return windowID
    }

    /// Upper bound on sheet-to-window parent hops. A sheet's owning window is
    /// normally its direct parent; the slack covers nested containers without
    /// letting a cyclic hierarchy walk forever.
    private static let maxParentHops = 4

    /// Follows a focused sheet to the window that owns it. A sheet (e.g. a
    /// Save panel attached to a document) can report as the focused window,
    /// but the movable window is the document window behind it, reached
    /// through the parent chain. A non-sheet element passes through
    /// unchanged, and an unresolvable sheet yields nil so the WindowServer
    /// ordering stands. A failed role read also yields nil: an element that
    /// cannot be told apart from a sheet must not be promoted. Expects
    /// `element` to already carry the messaging timeout, and applies it to
    /// every element it visits.
    private static func resolvingSheet(_ element: AXUIElement) -> AXUIElement? {
        var current = element
        var hops = 0
        while true {
            guard let role = role(of: current) else {
                return nil
            }
            guard role == kAXSheetRole else {
                if hops > 0 {
                    logger.info("focus: sheet resolved to its owner after hops=\(hops)")
                }
                return current
            }
            guard hops < maxParentHops else {
                return nil
            }
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID()
            else {
                return nil
            }
            let parent = value as! AXUIElement
            guard !CFEqual(parent, current) else {
                return nil
            }
            AXUIElementSetMessagingTimeout(parent, messagingTimeout)
            current = parent
            hops += 1
        }
    }

    private static func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        guard result == .success, let role = value as? String else {
            logger.info("focus: role lookup failed error=\(result.rawValue)")
            return nil
        }
        return role
    }

    /// Returns regular windows in preference order: the most recently active
    /// user application's windows first, with its focused window ahead of its
    /// siblings, then the remaining front-to-back WindowServer order. Kept
    /// pure so tests cover it directly.
    static func resolve(
        windowList: [[String: Any]],
        preferredPID: pid_t?,
        focusedWindowID: CGWindowID? = nil,
        excluding excludedPIDs: Set<pid_t>
    ) -> [FrontWindow] {
        var candidates: [FrontWindow] = []

        for window in windowList {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                  !excludedPIDs.contains(ownerPID),
                  let windowNumber = window[kCGWindowNumber as String] as? Int
            else {
                continue
            }
            // Skip windows that are too small (likely utility/overlay windows)
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double,
                  width > 5, height > 5
            else {
                continue
            }
            if let alpha = window[kCGWindowAlpha as String] as? Double, alpha <= 0 {
                continue
            }
            candidates.append(FrontWindow(id: CGWindowID(windowNumber), ownerPID: ownerPID))
        }

        guard let preferredPID else {
            return candidates
        }
        var preferred = candidates.filter { $0.ownerPID == preferredPID }
        // WindowServer z-order does not track input focus within one
        // application, so when Accessibility identified the focused window it
        // is promoted ahead of its siblings
        if let focusedWindowID, let index = preferred.firstIndex(where: { $0.id == focusedWindowID }), index > 0 {
            preferred.insert(preferred.remove(at: index), at: 0)
        }
        return preferred + candidates.filter { $0.ownerPID != preferredPID }
    }
}

// MARK: - Move Serialization

/// Runs move commands one at a time in arrival order. Hotkeys, AppleScript,
/// URLs and Shortcuts each start their own task, and a second command while a
/// move is still confirming or following its window would select the same
/// window again or interleave backend mutations. Later commands wait rather
/// than being refused, so a rapid hotkey sequence lands every move. An
/// admitted operation runs in an unstructured task, so cancelling the surface
/// task that queued it cannot abandon a move mid-mutation. An operation must
/// not call `run` on its own serializer: the inner call would queue behind
/// the operation awaiting it and deadlock.
@MainActor
final class MoveSerializer {
    static let shared = MoveSerializer()

    private var tail: Task<Void, Never>?

    func run<T: Sendable>(_ operation: @escaping @MainActor () async -> T) async -> T {
        let previous = tail
        let current = Task { @MainActor in
            await previous?.value
            return await operation()
        }
        let wrapper = Task { _ = await current.value }
        tail = wrapper
        let result = await current.value
        // Reset when the queue drains, so an idle serializer holds no task
        if tail == wrapper {
            tail = nil
        }
        return result
    }
}

// MARK: - Space Window Mover

/// Moves the front window to another Space, confirming the result before
/// reporting success. The bridged backend is asynchronous and the others return
/// nothing, so membership is the only trustworthy signal.
@MainActor
struct SpaceWindowMover {
    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "WindowMove")

    /// How a follow switch addresses the target Space. Local numbered and
    /// relative moves stay on the active display and switch by space ID; a
    /// globally numbered move may land on another display, which only the
    /// numbered Desktop route can reach.
    enum FollowTarget: Equatable {
        case space(id: Int)
        case desktop(number: Int, spaceID: Int)

        var spaceID: Int {
            switch self {
            case let .space(id):
                id
            case let .desktop(_, spaceID):
                spaceID
            }
        }
    }

    private let activateApp: @MainActor (pid_t) -> Void
    private let arrivalInterval: Duration
    private let arrivalTimeout: Duration
    private let confirmationInterval: Duration
    private let confirmationTimeout: Duration
    private let followAction: @MainActor (FollowTarget, pid_t) -> Void
    private let isProcessTrusted: () -> Bool
    private let canControlApplication: (pid_t) -> Bool
    private let locator: any FrontWindowLocating
    private let mover: any WindowMoving
    private let permitted: [WindowMoveBackend]
    private let raiser: any WindowRaising

    init(
        mover: any WindowMoving = SkyLightWindowMover(),
        locator: any FrontWindowLocating = SystemFrontWindowLocator(),
        raiser: any WindowRaising = AXWindowRaiser(),
        isProcessTrusted: @escaping () -> Bool = { Accessibility.canSwitchSpaces },
        canControlApplication: @escaping (pid_t) -> Bool = Accessibility.canControlApplication,
        followAction: @escaping @MainActor (FollowTarget, pid_t) -> Void = { target, ownerPID in
            switch target {
            case let .space(id):
                SpaceSwitcher.switchToSpace(id: id)
            case let .desktop(number, _):
                SpaceSwitcher.switchToDesktop(number: number)
            }
            NSRunningApplication(processIdentifier: ownerPID)?.activate()
        },
        activateApp: @escaping @MainActor (pid_t) -> Void = { ownerPID in
            NSRunningApplication(processIdentifier: ownerPID)?.activate()
        },
        // Injected so the ladder is testable: which backends a host permits
        // depends on its macOS version, so tests could not otherwise reach the
        // fall-through path
        permitted: [WindowMoveBackend] = Self.permittedBackends,
        confirmationTimeout: Duration = .milliseconds(400),
        confirmationInterval: Duration = .milliseconds(10),
        // Generous enough for a multi-Space swipe plus the snapshot debounce
        // that feeds the current-Space reading
        arrivalTimeout: Duration = .seconds(2),
        // Fine-grained so the re-raise lands within a frame of arrival: the
        // interval bounds how long an incumbent window stays visibly on top
        arrivalInterval: Duration = .milliseconds(10)
    ) {
        self.mover = mover
        self.locator = locator
        self.raiser = raiser
        self.isProcessTrusted = isProcessTrusted
        self.canControlApplication = canControlApplication
        self.followAction = followAction
        self.activateApp = activateApp
        self.permitted = permitted
        self.confirmationTimeout = confirmationTimeout
        self.confirmationInterval = confirmationInterval
        self.arrivalTimeout = arrivalTimeout
        self.arrivalInterval = arrivalInterval
    }

    /// Moves the front window to the Space at the given 1-based number on the
    /// current display, which indexes the same array `switchToSpace` uses
    /// with local numbering.
    func move(toSpaceNumber number: Int, follow: Bool, appState: AppState) async throws(MoveError) {
        let entries = appState.allSpaceEntries
        guard !entries.isEmpty else {
            throw .noSpacesAvailable
        }
        guard number >= 1, number <= entries.count else {
            throw .spaceOutOfRange(requested: number, max: entries.count)
        }
        let entry = entries[number - 1]
        guard entry.regularIndex != nil else {
            throw .spaceIsFullscreen(requested: number)
        }
        try await move(
            target: .space(id: entry.id),
            requested: number,
            follow: follow,
            entries: entries,
            appState: appState
        )
    }

    /// Moves the front window to the globally numbered Desktop, counting
    /// regular Spaces across every display in Mission Control order. The
    /// window may sit on any display, and following crosses the display
    /// boundary when the target lives on another one. The target is regular
    /// by construction: fullscreen Spaces carry no Desktop number.
    func move(toGlobalDesktop number: Int, follow: Bool, appState: AppState) async throws(MoveError) {
        let desktops = appState.globalDesktopEntries
        guard !desktops.isEmpty else {
            throw .noSpacesAvailable
        }
        guard number >= 1, number <= desktops.count else {
            throw .spaceOutOfRange(requested: number, max: desktops.count)
        }
        try await move(
            target: .desktop(number: number, spaceID: desktops[number - 1].entry.id),
            requested: number,
            follow: follow,
            entries: appState.allDisplaysSpaceInfo.flatMap(\.entries),
            appState: appState
        )
    }

    /// Moves the front window one Space left or right, skipping fullscreen
    /// Spaces and any whose IDs appear in `skippingSpaceIDs`. Without `wrap`
    /// either edge is an error rather than a silent no-op, so a script can
    /// tell a refusal from a move; the hotkeys pass the same wrap preference
    /// the switch hotkeys use.
    func moveRelative(
        goRight: Bool,
        follow: Bool,
        wrap: Bool = false,
        skippingSpaceIDs: Set<Int> = [],
        appState: AppState
    ) async throws(MoveError) {
        let entries = appState.allSpaceEntries
        guard !entries.isEmpty else {
            throw .noSpacesAvailable
        }
        let step = goRight ? 1 : -1
        var index = appState.currentSpace + step
        index = skippingIneligible(from: index, step: step, entries: entries, skipping: skippingSpaceIDs)
        if wrap, !entries.indices.contains(index - 1) {
            // Resume from the far end and walk inward, so both skip rules
            // apply to the wrapped side too. The walk cannot run past the
            // current Space: the front window keeps it eligible, and landing
            // back on it is caught as not being a move.
            index = skippingIneligible(
                from: goRight ? 1 : entries.count,
                step: step,
                entries: entries,
                skipping: skippingSpaceIDs
            )
            guard index != appState.currentSpace else {
                throw .spaceOutOfRange(requested: index, max: entries.count)
            }
        }
        guard entries.indices.contains(index - 1) else {
            throw .spaceOutOfRange(requested: index, max: entries.count)
        }
        try await move(
            target: .space(id: entries[index - 1].id),
            requested: index,
            follow: follow,
            entries: entries,
            appState: appState
        )
    }

    /// Advances a 1-based Space number past any fullscreen or skipped
    /// entries, stopping at the first eligible Space or at the edge it runs
    /// off.
    private func skippingIneligible(
        from start: Int,
        step: Int,
        entries: [SpaceEntry],
        skipping: Set<Int>
    ) -> Int {
        var index = start
        while entries.indices.contains(index - 1),
              entries[index - 1].regularIndex == nil || skipping.contains(entries[index - 1].id)
        {
            index += step
        }
        return index
    }

    private func move(
        target: FollowTarget,
        requested: Int,
        follow: Bool,
        entries: [SpaceEntry],
        appState: AppState
    ) async throws(MoveError) {
        let spaceID = target.spaceID
        // Checked before any move is issued, so a permission failure never
        // leaves the window relocated
        if follow, !isProcessTrusted() {
            throw .accessibilityNotTrusted
        }

        // `.optionOnScreenOnly` can include Stage Manager strip contents and
        // windows from inactive Spaces. Rank every plausible window first,
        // then accept the first one whose membership is currently visible.
        // Addressability is checked afterwards so a local command never
        // substitutes another display's window with a different candidate.
        let activeSpaceIDs = Set(appState.allDisplaysSpaceInfo.compactMap(\.activeSpaceID))
        var inspected = 0
        var located: (window: FrontWindow, source: Set<Int>)?
        for window in locator.frontWindows(fallbackPID: appState.lastUserApplicationPID) {
            inspected += 1
            let source = Set(mover.spaceIDs(forWindow: window.id))
            if source.isDisjoint(with: activeSpaceIDs) {
                Self.logger.info("""
                move: rejected wid=\(window.id) pid=\(window.ownerPID) \
                membership=\(source.sorted(), privacy: .public) not on an active Space
                """)
                continue
            }
            located = (window, source)
            break
        }
        guard let (window, source) = located else {
            Self.logger.info("move: target=\(spaceID) no candidate on an active Space (inspected=\(inspected))")
            throw .noWindowToMove
        }
        Self.logger.info("""
        move: target=\(spaceID) follow=\(follow) selected wid=\(window.id) pid=\(window.ownerPID) \
        source=\(source.sorted(), privacy: .public) active=\(activeSpaceIDs.sorted(), privacy: .public)
        """)

        // A sticky window is already everywhere, so treat it as moved
        if source.contains(spaceID) {
            Self.logger.info("move: wid=\(window.id) already on target \(spaceID)")
            raiseIfTrusted(window)
            await switchIfFollowing(follow, to: target, window: window, appState: appState)
            return
        }

        // The window list is global, but the caller's numbering defines which
        // Spaces are addressable: local numbering passes the menu bar
        // display's entries so a window on another display is not moved
        // across displays unasked, global numbering passes every display's
        guard source.contains(where: { id in entries.contains { $0.id == id } }) else {
            Self.logger.info("move: wid=\(window.id) membership is not addressable by this numbering")
            throw .noWindowToMove
        }
        // A window on a fullscreen Space is not a free-floating window, and the
        // private move leaves it in an unpredictable state
        guard !source.contains(where: { id in entries.contains { $0.id == id && $0.regularIndex == nil } }) else {
            Self.logger.info("move: wid=\(window.id) is on a fullscreen Space")
            throw .windowIsFullscreen
        }

        let backends = permitted.filter { mover.isAvailable($0) }
        guard !backends.isEmpty else {
            Self.logger.info("move: no backend available")
            throw .unsupported
        }

        for backend in backends {
            guard mover.perform(backend, windowID: window.id, spaceID: spaceID) else {
                Self.logger
                    .info("move: backend=\(String(describing: backend), privacy: .public) refused wid=\(window.id)")
                continue
            }
            let confirmed = await confirm(window: window, spaceID: spaceID, leaving: source)
            // The post-attempt membership makes a partial mutation visible: a
            // failed confirmation that still added the target is a copy or a
            // half-applied move, not a no-op
            Self.logger.info("""
            move: backend=\(String(describing: backend), privacy: .public) issued wid=\(window.id) \
            confirmed=\(confirmed) membership=\(mover.spaceIDs(forWindow: window.id).sorted(), privacy: .public)
            """)
            if confirmed {
                raiseIfTrusted(window)
                await switchIfFollowing(follow, to: target, window: window, appState: appState)
                return
            }
        }

        Self.logger.info("move: failed wid=\(window.id) target=\(spaceID)")
        throw .moveFailed(requested: requested)
    }

    /// Raised before any follow switch, so the window is already frontmost on
    /// the target Space when the switch arrives. Sending needs no permission of
    /// its own, so without Accessibility the raise is skipped silently, and a
    /// failed raise never fails the move.
    private func raiseIfTrusted(_ window: FrontWindow) {
        guard canControlApplication(window.ownerPID) else {
            return
        }
        raiser.raise(window)
    }

    /// Follows the window, then re-asserts its focus once the switch lands.
    /// The pre-switch raise targets a window on an inactive Space, which AX
    /// honours only empirically, so the raise and activation are repeated on
    /// arrival where both are ordinary same-Space operations.
    private func switchIfFollowing(
        _ follow: Bool,
        to target: FollowTarget,
        window: FrontWindow,
        appState: AppState
    ) async {
        guard follow else {
            return
        }
        followAction(target, window.ownerPID)
        guard await arrived(atSpaceID: target.spaceID, appState: appState) else {
            return
        }
        raiseIfTrusted(window)
        activateApp(window.ownerPID)
    }

    /// Waits for the switch to land on the target Space. The swipe gestures
    /// complete asynchronously, so arrival is polled the same way membership
    /// is confirmed. A cross-display follow also converges here: the numbered
    /// Desktop switch makes the target's display the active one, so the
    /// current space ID becomes the target's.
    private func arrived(atSpaceID spaceID: Int, appState: AppState) async -> Bool {
        var waited = Duration.zero
        while appState.currentSpaceID != spaceID {
            guard waited < arrivalTimeout else {
                return false
            }
            try? await Task.sleep(for: arrivalInterval)
            waited += arrivalInterval
        }
        return true
    }

    /// A move is only confirmed once the window is on the target *and* has left
    /// every Space it came from. Arriving without leaving is a copy, not a move,
    /// and reporting that as success would be a lie the caller cannot detect.
    private func confirm(window: FrontWindow, spaceID: Int, leaving source: Set<Int>) async -> Bool {
        var waited = Duration.zero
        while true {
            let current = Set(mover.spaceIDs(forWindow: window.id))
            if current.contains(spaceID), current.isDisjoint(with: source) {
                return true
            }
            guard waited < confirmationTimeout else {
                return false
            }
            try? await Task.sleep(for: confirmationInterval)
            waited += confirmationInterval
        }
    }

    /// Whether this host has a backend that can move a window at all, so the
    /// settings pane can say why the hotkeys do nothing instead of leaving
    /// them silent. Resolved once: capability does not change within a session.
    static let isSupported: Bool = {
        let mover = SkyLightWindowMover()
        return permittedBackends.contains { mover.isAvailable($0) }
    }()

    /// Backends this macOS release is known to honour. The legacy calls remain
    /// callable where Apple has neutered them, so availability alone would not
    /// rule them out: `SLSMoveWindowsToManagedSpace` gained validation in 14.5,
    /// and the compat-ID pair does nothing from 15.0 onwards.
    static var permittedBackends: [WindowMoveBackend] {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        // The bridged operation is capability-detected on every release
        var backends: [WindowMoveBackend] = [.bridged]
        guard version.majorVersion == 14 else {
            return backends
        }
        backends.append(version.minorVersion < 5 ? .managedSpace : .compatID)
        return backends
    }
}
