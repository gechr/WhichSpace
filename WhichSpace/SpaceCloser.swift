import AppKit
import os.log

// MARK: - Space Closer

/// Closes a Space the way the close button in Mission Control does.
///
/// WindowServer creates and destroys Spaces only for the process that owns
/// them - the Dock, or WindowManager on macOS 27 - and ignores
/// `SLSSpaceDestroy` from anyone else. Mission Control exposes the close
/// button as the `AXRemoveDesktop` action on each thumbnail in its Spaces
/// bar, and the thumbnails exist only while Mission Control is open, so
/// closing a Space opens Mission Control, removes the thumbnail and
/// dismisses it again.
@MainActor
final class SpaceCloser {
    /// Why a Space cannot be closed.
    enum Refusal: Error, Equatable {
        /// CGS no longer lists the Space
        case notFound
        /// A fullscreen app's Space, which closes by leaving fullscreen
        case fullscreen
        /// The active Space on its display
        case current
        /// The only Desktop on its display
        case lastDesktop
    }

    /// Where a closable Space sits in its display's Spaces bar.
    struct Target: Equatable {
        let spaceID: Int
        let displayID: String
        /// Position among the display's thumbnails, which follow CGS order
        /// with system Spaces left out
        let index: Int
        /// The number of thumbnails the display's Spaces bar holds
        let thumbnailCount: Int
        /// The number of displays CGS lists Spaces for
        let displayCount: Int
    }

    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "CloseSpace")
    private static let pollInterval = Duration.milliseconds(50)
    /// How long Mission Control gets to publish its thumbnails
    private static let thumbnailTimeout = Duration.seconds(2)
    /// How long WindowServer gets to drop the Space after the thumbnail goes
    private static let removalTimeout = Duration.seconds(3)
    private static let removeAction = "AXRemoveDesktop"
    private static let escapeKeyCode: CGKeyCode = 53

    private let appState: AppState
    private let displaySpaceProvider: DisplaySpaceProvider
    private let confirmAction: ConfirmAction
    private let openMissionControl: () -> Void

    init(
        appState: AppState,
        displaySpaceProvider: DisplaySpaceProvider,
        confirmAction: @escaping ConfirmAction,
        openMissionControl: @escaping () -> Void
    ) {
        self.appState = appState
        self.displaySpaceProvider = displaySpaceProvider
        self.confirmAction = confirmAction
        self.openMissionControl = openMissionControl
    }

    /// Whether the Space can close now: an inactive Desktop that is not the
    /// last on its display.
    func canClose(spaceID: Int) -> Bool {
        let displays = displaySpaceProvider.copyManagedDisplaySpaces() ?? []
        if case .success = Self.target(for: spaceID, in: displays) {
            return true
        }
        return false
    }

    /// Closes the Space, asking first when confirmation is on and it holds
    /// windows or its windows cannot be read. Beeps when the Space cannot be
    /// closed. A close already under way, including one waiting on its
    /// confirmation, ignores the call.
    func close(spaceID: Int) {
        guard !appState.spaceEditInProgress else {
            return
        }
        // Read CGS afresh: the snapshot can trail a Space being added or
        // removed, and a stale position would close a different Space
        if case let .failure(refusal) = currentTarget(for: spaceID) {
            Self.logger.info("Not closing Space \(spaceID) (\(String(describing: refusal), privacy: .public))")
            NSSound.beep()
            return
        }
        appState.spaceEditInProgress = true
        let occupancy = displaySpaceProvider.windowOccupancy(forSpaceIDs: [spaceID])
        if Self.needsConfirmation(occupancy, enabled: appState.store.confirmCloseSpace) {
            guard confirmAction(
                Localization.confirmCloseSpace,
                Localization.detailCloseSpace,
                Localization.actionCloseSpace,
                true
            ) else {
                appState.spaceEditInProgress = false
                return
            }
        }
        Task {
            await remove(spaceID)
            appState.spaceEditInProgress = false
        }
    }

    /// Whether closing asks first: only with confirmation turned on, and
    /// then whenever the Space has windows or they could not be read.
    nonisolated static func needsConfirmation(_ occupancy: WindowOccupancy, enabled: Bool) -> Bool {
        guard enabled else {
            return false
        }
        switch occupancy {
        case let .known(spaces):
            return !spaces.isEmpty
        case .unknown:
            return true
        }
    }

    private func currentTarget(for spaceID: Int) -> Result<Target, Refusal> {
        Self.target(for: spaceID, in: displaySpaceProvider.copyManagedDisplaySpaces() ?? [])
    }

    private func remove(_ spaceID: Int) async {
        let clock = ContinuousClock()
        let start = clock.now
        openMissionControl()

        var thumbnail: AXUIElement?
        while thumbnail == nil, clock.now - start < Self.thumbnailTimeout {
            try? await Task.sleep(for: Self.pollInterval)
            // Resolve the position on every poll, so a reorder or a Space
            // change while the confirmation was open never retargets the close
            guard case let .success(target) = currentTarget(for: spaceID) else {
                Self.logger.info("Space \(spaceID) can no longer close")
                break
            }
            thumbnail = MissionControlSpacesBar.thumbnails(for: target).flatMap {
                Self.thumbnail(for: target, in: $0, canRemove: MissionControlSpacesBar.canRemove)
            }
            // A same-count reorder during the lookup keeps the count right but
            // moves the Space, so the plan must still hold afterwards
            if thumbnail != nil, currentTarget(for: spaceID) != .success(target) {
                thumbnail = nil
            }
        }
        guard let thumbnail else {
            Self.logger.info("Mission Control showed no matching thumbnail for Space \(spaceID)")
            Self.dismissMissionControl()
            NSSound.beep()
            return
        }

        let result = AXUIElementPerformAction(thumbnail, Self.removeAction as CFString)
        try? await Task.sleep(for: Self.pollInterval)
        Self.dismissMissionControl()
        guard result == .success else {
            Self.logger.info("Mission Control refused to close Space \(spaceID) (AX error \(result.rawValue))")
            NSSound.beep()
            return
        }
        await refreshOnceRemoved(spaceID, clock: clock, start: start)
    }

    /// WindowServer drops the Space well before any Space change event
    /// arrives, so the menu bar updates as soon as the Space is gone. A read
    /// that lists no displays proves nothing and is retried.
    private func refreshOnceRemoved(_ spaceID: Int, clock: ContinuousClock, start: ContinuousClock.Instant) async {
        var removed = false
        while !removed, clock.now - start < Self.thumbnailTimeout + Self.removalTimeout {
            let displays = displaySpaceProvider.copyManagedDisplaySpaces() ?? []
            removed = !displays.isEmpty && Self.target(for: spaceID, in: displays) == .failure(.notFound)
            if !removed {
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
        if !removed {
            Self.logger.info("Space \(spaceID) was still listed when removal polling ended")
        }
        appState.forceSpaceUpdate()
    }

    /// Escape only while the Spaces bar is on screen, otherwise it would land
    /// in the frontmost app.
    private static func dismissMissionControl() {
        guard MissionControlSpacesBar.isShowing else {
            return
        }
        pressEscape()
    }

    private static func pressEscape() {
        for keyDown in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: escapeKeyCode, keyDown: keyDown)?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Planning

    /// Locates the Space in its display's Spaces bar, or explains why it
    /// cannot be closed.
    nonisolated static func target(for spaceID: Int, in displays: [NSDictionary]) -> Result<Target, Refusal> {
        for display in displays {
            guard let spaces = display["Spaces"] as? [[String: Any]],
                  let displayID = display["Display Identifier"] as? String
            else {
                continue
            }
            let listed = spaces.filter { !ManagedSpaceKind.isSystemSpace($0) }
            guard let index = listed.firstIndex(where: { ($0["ManagedSpaceID"] as? Int) == spaceID }) else {
                continue
            }
            guard listed[index]["TileLayoutManager"] == nil else {
                return .failure(.fullscreen)
            }
            // An unknown active Space could be this one
            guard let activeSpaceID = (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int,
                  activeSpaceID != spaceID
            else {
                return .failure(.current)
            }
            guard listed.count(where: { $0["TileLayoutManager"] == nil }) > 1 else {
                return .failure(.lastDesktop)
            }
            return .success(Target(
                spaceID: spaceID,
                displayID: displayID,
                index: index,
                thumbnailCount: listed.count,
                displayCount: displays.count
            ))
        }
        return .failure(.notFound)
    }

    /// The target's thumbnail, provided the bar holds exactly the Spaces CGS
    /// lists. Any other count means the two disagree about which Space sits
    /// where, and the position could name a different Space.
    nonisolated static func thumbnail<Thumbnail>(
        for target: Target,
        in thumbnails: [Thumbnail],
        canRemove: (Thumbnail) -> Bool
    ) -> Thumbnail? {
        guard thumbnails.count == target.thumbnailCount, canRemove(thumbnails[target.index]) else {
            return nil
        }
        return thumbnails[target.index]
    }

    /// The display group showing the target's Spaces: the one Mission
    /// Control reports for the target's display, or the only group when CGS
    /// lists a single display. With several displays a lone group may belong
    /// to another display that Mission Control drew first.
    nonisolated static func displayGroup<Group>(
        for displayID: CGDirectDisplayID?,
        in groups: [Group],
        displayCount: Int,
        groupDisplayID: (Group) -> CGDirectDisplayID?
    ) -> Group? {
        if groups.count == 1, displayCount == 1 {
            return groups[0]
        }
        guard let displayID else {
            return nil
        }
        return groups.first { groupDisplayID($0) == displayID }
    }
}

// MARK: - Mission Control Spaces Bar

/// Reads Mission Control's Spaces bar through Accessibility. WindowManager
/// draws Mission Control on macOS 27 and the Dock does before it. Both use
/// the same element identifiers.
@MainActor
enum MissionControlSpacesBar {
    private static let owners = ["com.apple.WindowManager", "com.apple.dock"]
    /// Deep enough for the Dock, which nests the display groups one level
    /// further down than WindowManager
    private static let searchDepth = 3

    /// Whether Mission Control is on screen with its Spaces bar.
    static var isShowing: Bool {
        !displayGroups().isEmpty
    }

    /// The thumbnails in the target display's Spaces bar, or nil while
    /// Mission Control has not published one.
    // swiftlint:disable:next discouraged_optional_collection
    static func thumbnails(for target: SpaceCloser.Target) -> [AXUIElement]? {
        let groups = displayGroups()
        guard !groups.isEmpty else {
            return nil
        }
        let group = SpaceCloser.displayGroup(
            for: cgDisplayID(for: target.displayID),
            in: groups,
            displayCount: target.displayCount
        ) {
            number($0, "AXDisplayID")
        }
        var lists: [AXUIElement] = []
        if let group {
            collect(group, identifier: "mc.spaces.list", depth: 0, into: &lists)
        }
        return lists.first.map(children)
    }

    /// Every display's Spaces bar with its cells, empty while
    /// Mission Control is closed.
    ///
    /// - Parameter previous: The last reading. A bar whose cells have not moved
    ///   has the same height, which saves asking for it.
    static func bars(previous: [MissionControlLabels.Bar] = []) -> [MissionControlLabels.Bar] {
        displayGroups().map { group in
            var lists: [AXUIElement] = []
            collect(group, identifier: "mc.spaces.list", depth: 0, into: &lists)
            let displayID = number(group, "AXDisplayID")
            let cells = lists.first.map(children)?.compactMap(cell) ?? []
            if let same = previous.first(where: { $0.displayID == displayID && $0.cells == cells }) {
                return same
            }
            let height = lists.first.flatMap(frame).map { Double($0.height) } ?? 0
            return MissionControlLabels.Bar(displayID: displayID, cells: cells, height: height)
        }
    }

    /// Where Mission Control is taking each window it shows, known from the
    /// moment it opens.
    static func windowFrames() -> [CGRect] {
        displayGroups().flatMap(children)
            .filter { string($0, kAXRoleAttribute) == kAXButtonRole }
            .compactMap(frame)
    }

    /// The process that draws Mission Control on macOS 27
    static var windowManagerPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: owners[0]).first?.processIdentifier
    }

    private static func cell(_ element: AXUIElement) -> MissionControlLabels.Cell? {
        frame(element).map { MissionControlLabels.Cell(title: string(element, kAXTitleAttribute) ?? "", frame: $0) }
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXFrame" as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        var frame = CGRect.zero
        // The type ID check above makes the cast safe
        // swiftlint:disable:next force_cast
        return AXValueGetValue(value as! AXValue, .cgRect, &frame) ? frame : nil
    }

    /// The per-display groups of whichever process draws Mission Control.
    private static func displayGroups() -> [AXUIElement] {
        for bundleID in owners where WSCanControlApplication(bundleID as CFString) {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                var groups: [AXUIElement] = []
                collect(
                    AXUIElementCreateApplication(app.processIdentifier),
                    identifier: "mc.display",
                    depth: 0,
                    into: &groups
                )
                if !groups.isEmpty {
                    return groups
                }
            }
        }
        return []
    }

    static func canRemove(_ element: AXUIElement) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else {
            return false
        }
        return (names as? [String])?.contains("AXRemoveDesktop") == true
    }

    /// "Main" stands for every display when displays share their Spaces.
    static func cgDisplayID(for displayID: String) -> CGDirectDisplayID? {
        guard displayID != "Main", let uuid = CFUUIDCreateFromString(nil, displayID as CFString) else {
            return CGMainDisplayID()
        }
        let resolved = CGDisplayGetDisplayIDFromUUID(uuid)
        return resolved == kCGNullDirectDisplay ? nil : resolved
    }

    /// Collects elements carrying the identifier, descending only through
    /// groups so the Dock's tile list is never walked.
    private static func collect(
        _ element: AXUIElement,
        identifier: String,
        depth: Int,
        into found: inout [AXUIElement]
    ) {
        for child in children(element) {
            if string(child, kAXIdentifierAttribute) == identifier {
                found.append(child)
            } else if depth < searchDepth, string(child, kAXRoleAttribute) == kAXGroupRole {
                collect(child, identifier: identifier, depth: depth + 1, into: &found)
            }
        }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        // A stalled Mission Control process must not freeze the menu bar
        // for the default Accessibility messaging timeout.
        AXUIElementSetMessagingTimeout(element, 0.075)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
            return []
        }
        let elements = value as? [AXUIElement] ?? []
        for child in elements {
            AXUIElementSetMessagingTimeout(child, 0.075)
        }
        return elements
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func number(_ element: AXUIElement, _ attribute: String) -> UInt32? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return (value as? NSNumber)?.uint32Value
    }
}
