import AppKit
import Darwin

// MARK: - Space Switching via Synthetic Dock-Swipe Gestures

/// Switches spaces instantly by posting synthetic trackpad dock-swipe gesture events.
///
/// This avoids the sliding animation and works for any number of spaces without
/// external dependencies. The technique simulates what macOS does when a fast
/// three-finger swipe is detected on the trackpad.
enum SpaceSwitcher {
    // MARK: - Private CGEvent Field Constants

    /// Undocumented CGEventField values used by the macOS gesture subsystem.
    private enum Field {
        static let eventType = CGEventField(rawValue: 55)!
        static let gestureHIDType = CGEventField(rawValue: 110)!
        static let gestureSwipeMask = CGEventField(rawValue: 115)!
        static let gestureSwipeMotion = CGEventField(rawValue: 123)!
        static let gestureSwipeProgress = CGEventField(rawValue: 124)!
        static let gestureSwipePositionX = CGEventField(rawValue: 125)!
        static let gestureSwipePositionY = CGEventField(rawValue: 126)!
        static let gestureSwipeVelocityX = CGEventField(rawValue: 129)!
        static let gestureSwipeVelocityY = CGEventField(rawValue: 130)!
        static let gesturePhase = CGEventField(rawValue: 132)!
        static let gesturePhase2 = CGEventField(rawValue: 134)!
        static let gestureFlavor = CGEventField(rawValue: 138)!
        static let eventTimestamp = CGEventField(rawValue: 169)!
        static let iohidPayload: UInt16 = 4205
    }

    /// CGS event type constants.
    private enum EventType {
        /// Raw touches, sent alongside every swipe
        static let gesture: Int64 = 29
        static let dockControl: Int64 = 30
    }

    /// IOHIDEventType for dock swipe gestures.
    private static let hidTypeDockSwipe: Int64 = 23

    /// Gesture phase constants.
    private enum Phase {
        static let began: Int64 = 1
        static let changed: Int64 = 2
        static let ended: Int64 = 4
    }

    /// Horizontal motion constant.
    private static let horizontalMotion: Int64 = 1

    /// CGS symbolic hotkey IDs used for classic switching.
    private enum HotKey {
        /// "Switch to Desktop 1"; Desktops 2-16 follow consecutively.
        static let firstDesktop: CGSSymbolicHotKey = 118
        /// Desktops beyond this have no "Switch to Desktop N" hotkey.
        static let maxDesktops = 16
        /// "Move left a space" (Ctrl+Left by default).
        static let moveLeft: CGSSymbolicHotKey = 79
        /// "Move right a space" (Ctrl+Right by default).
        static let moveRight: CGSSymbolicHotKey = 81
    }

    /// Base swipe velocity, scaled by step count so multi-Space jumps stay instant.
    private static let swipeVelocity = 2000.0

    /// The smallest non-zero 16.16 fixed-point progress keeps the direction
    /// and leaves the animation nothing visible to draw. Velocity commits the
    /// switch. A near-zero float lands on a Space whose windows may never
    /// paint, and full travel makes the switch visibly animate, flashing the
    /// previous Space on macOS 27 before it lands.
    private static let swipeProgress = 0.000016

    /// Predicted space index per display for switches whose CGS state hasn't
    /// caught up yet. During rapid successive switches CGS still reports the
    /// pre-switch space, which would make step counts wrong.
    @MainActor private static var predictions: [String: Prediction] = [:]

    /// A predicted landing position, kept until its display reaches the
    /// predicted Space or the prediction expires.
    struct Prediction: Equatable {
        let index: Int
        let spaceID: Int
        let madeAt: Date
    }

    /// How long a prediction stays trusted. Rapid successive switches land
    /// within milliseconds, so an older prediction that CGS still contradicts
    /// means the posted events never took effect and trusting it would route
    /// later switches from a space the user never reached.
    private static let predictionLifetime: TimeInterval = 1

    /// The trusted predicted index for a display, or nil once expired.
    @MainActor private static func prediction(for display: ManagedDisplay) -> Int? {
        validPrediction(predictions[display.identifier], in: display.spaces.map(\.id), now: Date())
    }

    /// The predicted index, provided the prediction is live and the index
    /// still names the predicted Space. A Space added, removed or reordered
    /// since the prediction moves the index, and trusting it would count a
    /// switch from the wrong Space or step outside the display's Spaces.
    static func validPrediction(_ prediction: Prediction?, in spaceIDs: [Int], now: Date) -> Int? {
        guard let prediction,
              now.timeIntervalSince(prediction.madeAt) < predictionLifetime,
              spaceIDs.indices.contains(prediction.index),
              spaceIDs[prediction.index] == prediction.spaceID
        else {
            return nil
        }
        return prediction.index
    }

    @MainActor private static func recordPrediction(_ index: Int, spaceID: Int, for display: String) {
        predictions[display] = Prediction(index: index, spaceID: spaceID, madeAt: Date())
    }

    /// Settles switch predictions against a real space snapshot. The
    /// applied display states also judge any recorded gesture switches, so
    /// bounce detection sees exactly the snapshot that triggered the call
    /// rather than a fresh CGS read that may already show a newer transition.
    @MainActor static func resetPredictions(appliedDisplays: [DisplaySpaceInfo]) {
        fullscreenActivation.cancel()
        detectGestureBounces(in: appliedDisplays)
        predictions = settledPredictions(predictions, appliedDisplays: appliedDisplays, now: Date())
        restoreParkedWindowIfReady()
    }

    /// The predictions a snapshot leaves standing. A rapid burst of switches
    /// lands snapshots for each intermediate Space, and clearing on those
    /// would count the next switch from a Space the burst has already left,
    /// sending an extra gesture. So a prediction clears only once its display
    /// shows the predicted Space, and otherwise lasts out its lifetime.
    static func settledPredictions(
        _ predictions: [String: Prediction],
        appliedDisplays: [DisplaySpaceInfo],
        now: Date
    ) -> [String: Prediction] {
        predictions.filter { display, prediction in
            let arrived = appliedDisplays.first { $0.displayID == display }?.activeSpaceID == prediction.spaceID
            return !arrived && now.timeIntervalSince(prediction.madeAt) < predictionLifetime
        }
    }

    // MARK: - Bounce Fallback

    /// A posted gesture switch remembered past prediction clearing. A
    /// snapshot showing the target current arms the record; a later snapshot
    /// showing the origin current again while armed is a bounce, meaning the
    /// system performed the switch and immediately reversed it.
    struct GestureSwitch: Equatable {
        let originSpaceID: Int
        let targetSpaceID: Int
        let madeAt: Date
        var armed = false
    }

    /// The most recent gesture switch per display. Reaching the target does
    /// not remove an entry: a switch can commit and be reversed straight
    /// back, so each entry stays judgeable until it ages out of the window.
    @MainActor private static var gestureSwitches: [String: GestureSwitch] = [:]

    /// Bounced gesture switches observed so far this session.
    @MainActor private static var gestureBounceCount = 0

    /// Whether switching has fallen back to the classic route because
    /// gesture switches bounced.
    @MainActor private static var prefersClassicAfterBounces = false

    /// Called when bounces end instant switching for the session.
    @MainActor static var onInstantSwitchingLost: (() -> Void)?

    /// Whether a switch skips the animation, short of a window being dragged.
    @MainActor static var switchesInstantly: Bool {
        !usesClassicSwitching && !prefersClassicAfterBounces
    }

    /// How long after posting a record stays judgeable. Past this a return
    /// to the origin Space is plausibly the user's own switch back.
    static let gestureBounceWindow: TimeInterval = 0.35

    /// Bounces tolerated before switching falls back to the classic route,
    /// so one coincidental user return does not flip the session.
    static let gestureBounceFallbackThreshold = 2

    /// What an applied snapshot means for a recorded gesture switch.
    enum GestureSwitchJudgement: Equatable {
        case keep(GestureSwitch)
        case drop
        case bounce
    }

    /// Judges one recorded switch against the Space now current on its
    /// display. Arming requires the target to have been seen current, so an
    /// origin sighting from a switch that has not visibly landed yet never
    /// counts. A pure transition kept separate from event posting so it can
    /// be covered without changing the test runner's active Space.
    static func judgeGestureSwitch(
        _ record: GestureSwitch,
        currentSpaceID: Int,
        age: TimeInterval
    ) -> GestureSwitchJudgement {
        guard age <= gestureBounceWindow, record.originSpaceID != record.targetSpaceID else {
            return .drop
        }
        if currentSpaceID == record.targetSpaceID {
            var armed = record
            armed.armed = true
            return .keep(armed)
        }
        if record.armed, currentSpaceID == record.originSpaceID {
            return .bounce
        }
        return .keep(record)
    }

    /// Whether enough bounces have accumulated to abandon gesture switching.
    static func shouldFallBackToClassic(bounceCount: Int) -> Bool {
        bounceCount >= gestureBounceFallbackThreshold
    }

    @MainActor private static func recordGestureSwitch(
        from originSpaceID: Int,
        to targetSpaceID: Int,
        for display: String
    ) {
        gestureSwitches[display] = GestureSwitch(
            originSpaceID: originSpaceID,
            targetSpaceID: targetSpaceID,
            madeAt: Date()
        )
    }

    /// Judges recorded gesture switches against the applied snapshot. After
    /// `gestureBounceFallbackThreshold` bounces every later switch takes the
    /// classic route for the rest of the session, which does not post
    /// gestures and so cannot bounce.
    @MainActor private static func detectGestureBounces(in appliedDisplays: [DisplaySpaceInfo]) {
        guard !prefersClassicAfterBounces, !gestureSwitches.isEmpty else {
            return
        }
        let now = Date()
        for display in appliedDisplays {
            guard let record = gestureSwitches[display.displayID],
                  let currentSpaceID = display.activeSpaceID
            else {
                continue
            }
            switch judgeGestureSwitch(
                record,
                currentSpaceID: currentSpaceID,
                age: now.timeIntervalSince(record.madeAt)
            ) {
            case let .keep(updated):
                gestureSwitches[display.displayID] = updated
            case .drop:
                gestureSwitches[display.displayID] = nil
            case .bounce:
                gestureSwitches[display.displayID] = nil
                gestureBounceCount += 1
            }
        }
        if shouldFallBackToClassic(bounceCount: gestureBounceCount) {
            prefersClassicAfterBounces = true
            onInstantSwitchingLost?()
            NSLog("SpaceSwitcher: gesture switches keep bouncing back, using classic switching for this session")
        }
    }

    // MARK: - Public API

    /// Switches to the space with the given CGS space ID.
    /// Posts synthetic dock-swipe gestures to move from the current space to the target.
    @discardableResult
    @MainActor static func switchToSpace(
        id targetSpaceID: Int,
        fromStatusItemClick: Bool = false
    ) -> Bool {
        switchToTarget(.id(targetSpaceID), fromStatusItemClick: fromStatusItemClick)
    }

    @MainActor static func switchToSpace(position: Int, onDisplay displayID: String) -> Bool {
        switchToTarget(.local(position, onDisplay: displayID))
    }

    @MainActor private static func switchToTarget(
        _ target: SwitchTarget,
        fromStatusItemClick: Bool = false
    ) -> Bool {
        fullscreenActivation.cancel()
        let conn = _CGSDefaultConnection()
        let displays = systemOrdered(managedDisplays(connection: conn))
        let classic = requiresClassicPath(fromStatusItemClick: fromStatusItemClick)
        let focus = CGSDisplaySpaceProvider().copyActiveMenuBarDisplayIdentifier()
        guard let receiving = switchingDisplay(in: displays, classic: classic, focusedDisplay: focus),
              let route = desktopSwitchRoute(
                  to: target,
                  activeDisplayID: receiving.identifier,
                  focusedDisplayID: focus,
                  displays: presentationOrdered(displays),
                  cgsDisplays: displays,
                  predictedIndex: prediction(for:),
                  gestureBounds: { classic ? nil : DisplayGeometry.bounds(forDisplayIdentifier: $0) }
              )
        else {
            return false
        }
        switch route {
        case .alreadyVisible:
            return true
        case let .activeDisplay(spaceID):
            return switchToSpace(id: spaceID, on: receiving, classic: classic, connection: conn)
        case let .targetedGesture(displayID, spaceID, location):
            guard let display = displays.first(where: { $0.identifier == displayID }) else {
                return false
            }
            return switchToSpace(id: spaceID, on: display, classic: false, connection: conn, gestureLocation: location)
        case let .focusedDisplay(spaceID):
            guard let display = displays.first(where: { $0.identifier == focus }) else {
                return false
            }
            return switchToSpace(id: spaceID, on: display, classic: true, connection: conn)
        case let .otherDisplay(hotKey):
            return postHotKey(hotKey)
        case let .fullscreen(spaceID):
            selectFullscreenSpace(spaceID)
            return true
        }
    }

    @MainActor private static func switchToSpace(
        id targetSpaceID: Int,
        on display: ManagedDisplay,
        classic: Bool,
        connection conn: Int32,
        gestureLocation: CGPoint? = nil
    ) -> Bool {
        guard let cgsCurrentIndex = display.spaces.firstIndex(where: { $0.id == display.currentSpaceID }),
              let targetIndex = display.spaces.firstIndex(where: { $0.id == targetSpaceID })
        else {
            NSLog(
                "SpaceSwitcher: could not find current (%d) or target (%d) space",
                display.currentSpaceID,
                targetSpaceID
            )
            return false
        }

        let currentIndex = display.predictedIndex(prediction(for: display)) ?? cgsCurrentIndex

        guard currentIndex != targetIndex else {
            if display.identifier != "Main", let focused = CGSCopyActiveMenuBarDisplayIdentifier(conn) {
                // Already visible on a different display: let the shortcut
                // focus its window rather than reporting an empty switch.
                return focused.takeRetainedValue() as String == display.identifier
            }
            return true
        }

        let steps = abs(targetIndex - currentIndex)
        let goRight = targetIndex > currentIndex

        if classic {
            guard classicSwitch(toSpaceID: targetSpaceID, goRight: goRight, steps: steps, connection: conn) else {
                return false
            }
        } else {
            parkKeyWindowIfNeeded(currentSpaceID: display.currentSpaceID, gestureLocation: gestureLocation)
            let velocity = swipeVelocity * Double(steps)
            let direction = goRight ? 1 : -1
            // Each completed gesture moves one Space, so recording per step
            // keeps a partial multi-step failure attributable to the Space
            // the posted gestures actually reached
            for step in 1 ... steps {
                guard postSwipeGesture(goRight: goRight, velocity: velocity, at: gestureLocation) else {
                    return false
                }
                recordGestureSwitch(
                    from: display.currentSpaceID,
                    to: display.spaces[currentIndex + direction * step].id,
                    for: display.identifier
                )
            }
        }

        recordPrediction(targetIndex, spaceID: display.spaces[targetIndex].id, for: display.identifier)
        return true
    }

    /// Local shortcuts count every Space on the display receiving the event.
    /// Global shortcuts count regular Desktops in presentation order.
    @discardableResult
    @MainActor static func switchToDesktop(number: Int, local: Bool = false) -> Bool {
        switchToTarget(local ? .local(number) : .global(number))
    }

    /// Switches one Space left or right on the receiving display, clamped at the
    /// edges unless `wrap` is true, in which case scrolling past either edge
    /// wraps around to the opposite end. Spaces whose IDs appear in
    /// `skippingSpaceIDs` are jumped over, landing on the nearest remaining
    /// Space in the direction of travel.
    /// Returns whether a switch was actually performed, so callers can skip
    /// feedback (e.g. haptics) when the gesture was a no-op.
    @discardableResult
    @MainActor static func switchRelative(
        goRight: Bool,
        wrap: Bool = false,
        skippingSpaceIDs: Set<Int> = []
    ) -> Bool {
        fullscreenActivation.cancel()
        let conn = _CGSDefaultConnection()

        let classicRoute = requiresClassicPath()
        guard let (display, currentIndex, targetIndex) = relativeSwitchRoute(
            in: managedDisplays(connection: conn),
            classic: classicRoute,
            goRight: goRight,
            wrap: wrap,
            skipping: skippingSpaceIDs
        ) else {
            return false
        }

        // A wrap reaches its target by stepping back across the intermediate
        // Spaces, so the posted direction follows the index delta rather than
        // the requested one.
        let steps = abs(targetIndex - currentIndex)
        let stepsRight = targetIndex > currentIndex
        let target = display.spaces[targetIndex].id
        if !classicRoute {
            parkKeyWindowIfNeeded(
                currentSpaceID: display.currentSpaceID
            )
        }
        if steps == 1 {
            guard postStep(goRight: stepsRight, velocity: swipeVelocity, classic: classicRoute) else {
                return false
            }
            if !classicRoute {
                recordGestureSwitch(
                    from: display.currentSpaceID,
                    to: target,
                    for: display.identifier
                )
            }
        } else if classicRoute {
            guard classicSwitch(toSpaceID: target, goRight: stepsRight, steps: steps, connection: conn) else {
                return false
            }
        } else {
            let velocity = swipeVelocity * Double(steps)
            let direction = stepsRight ? 1 : -1
            // Each completed gesture moves one Space, so recording per step
            // keeps a partial multi-step failure attributable to the Space
            // the posted gestures actually reached
            for step in 1 ... steps {
                guard postSwipeGesture(goRight: stepsRight, velocity: velocity) else {
                    return false
                }
                recordGestureSwitch(
                    from: display.currentSpaceID,
                    to: display.spaces[currentIndex + direction * step].id,
                    for: display.identifier
                )
            }
        }

        recordPrediction(targetIndex, spaceID: display.spaces[targetIndex].id, for: display.identifier)
        return true
    }

    @MainActor static func relativeSwitchRoute(
        in displays: [ManagedDisplay],
        classic: Bool,
        goRight: Bool,
        wrap: Bool,
        skipping: Set<Int> = [],
        pointer: @autoclosure () -> CGPoint? = CGEvent(source: nil)?.location,
        focusedDisplay: String? = CGSDisplaySpaceProvider().copyActiveMenuBarDisplayIdentifier(),
        bounds: (String) -> CGRect? = DisplayGeometry.bounds(forDisplayIdentifier:)
    ) -> (display: ManagedDisplay, currentIndex: Int, targetIndex: Int)? {
        guard let display = switchingDisplay(
            in: displays, classic: classic, pointer: pointer(), focusedDisplay: focusedDisplay, bounds: bounds
        ) else {
            return nil
        }
        guard let observed = display.spaces.firstIndex(where: { $0.id == display.currentSpaceID }) else {
            NSLog("SpaceSwitcher: could not find current space (%d)", display.currentSpaceID)
            return nil
        }
        let current = prediction(for: display) ?? observed
        guard let target = relativeTargetIndex(
            from: current, goRight: goRight, wrap: wrap, spaceIDs: display.spaces.map(\.id), skipping: skipping
        ) else {
            return nil
        }
        return (display, current, target)
    }

    /// The index a relative switch lands on: the nearest index in the
    /// direction of travel whose Space ID is not skipped. When the scan runs
    /// off the edge and `wrap` is true, it resumes from the opposite end and
    /// stops before reaching the current index again. Nil when no Space
    /// qualifies. A pure routing decision kept separate from event posting so
    /// skip and wrap behavior can be covered without changing the test
    /// runner's active Space.
    static func relativeTargetIndex(
        from currentIndex: Int,
        goRight: Bool,
        wrap: Bool,
        spaceIDs: [Int],
        skipping: Set<Int> = []
    ) -> Int? {
        let direction = goRight ? 1 : -1
        var index = currentIndex + direction
        while spaceIDs.indices.contains(index) {
            if !skipping.contains(spaceIDs[index]) {
                return index
            }
            index += direction
        }
        guard wrap else {
            return nil
        }
        index = goRight ? 0 : spaceIDs.count - 1
        while spaceIDs.indices.contains(index), index != currentIndex {
            if !skipping.contains(spaceIDs[index]) {
                return index
            }
            index += direction
        }
        return nil
    }

    // MARK: - CGS Dictionary Decoding

    /// Typed view of a single space returned by `CGSCopyManagedDisplaySpaces`.
    struct ManagedSpace {
        let id: Int
        let isFullscreen: Bool
        let tileOwners: [pid_t]

        init?(dict: [String: Any]) {
            guard let id = dict["ManagedSpaceID"] as? Int, !ManagedSpaceKind.isSystemSpace(dict) else {
                return nil
            }
            self.id = id
            let layout = dict["TileLayoutManager"] as? [String: Any]
            isFullscreen = layout != nil
            tileOwners = layout.map(SpaceSnapshotService.tileOwners(in:)) ?? []
        }
    }

    /// Typed view of a single display returned by `CGSCopyManagedDisplaySpaces`.
    struct ManagedDisplay {
        let identifier: String
        let spaces: [ManagedSpace]
        let currentSpaceID: Int

        init?(dict: [String: Any]) {
            guard let identifier = dict["Display Identifier"] as? String,
                  let spacesRaw = dict["Spaces"] as? [[String: Any]],
                  let currentDict = dict["Current Space"] as? [String: Any],
                  let currentSpaceID = currentDict["ManagedSpaceID"] as? Int
            else {
                return nil
            }
            self.identifier = identifier
            spaces = spacesRaw.compactMap(ManagedSpace.init(dict:))
            self.currentSpaceID = currentSpaceID
        }

        func predictedIndex(_ index: Int?) -> Int? {
            index.flatMap { spaces.indices.contains($0) ? $0 : nil }
        }

        func currentSpaceID(predictedIndex index: Int?) -> Int {
            predictedIndex(index).map { spaces[$0].id } ?? currentSpaceID
        }
    }

    /// Untargeted gestures land under the pointer. Classic key events go to the focused display.
    @MainActor private static func switchingDisplay(
        in displays: [ManagedDisplay],
        classic: Bool,
        focusedDisplay: String? = CGSDisplaySpaceProvider().copyActiveMenuBarDisplayIdentifier()
    ) -> ManagedDisplay? {
        switchingDisplay(
            in: displays,
            classic: classic,
            pointer: CGEvent(source: nil)?.location,
            focusedDisplay: focusedDisplay,
            bounds: DisplayGeometry.bounds(forDisplayIdentifier:)
        )
    }

    static func switchingDisplay(
        in displays: [ManagedDisplay],
        classic: Bool,
        pointer: @autoclosure () -> CGPoint?,
        focusedDisplay: String?,
        bounds: (String) -> CGRect?
    ) -> ManagedDisplay? {
        if !classic, let pointer = pointer(),
           let display = displays.first(where: { bounds($0.identifier)?.contains(pointer) == true })
        {
            return display
        }
        return displays.first { $0.identifier == focusedDisplay } ?? displays.first
    }

    /// The displays in the order the menu bar numbers their Desktops. A
    /// physical presentation reorder only affects numbering when the menu bar
    /// shows every display and the user has not chosen to preserve the
    /// numbers assigned by macOS, matching the snapshot's gating.
    @MainActor private static func presentationOrdered(_ displays: [ManagedDisplay]) -> [ManagedDisplay] {
        let store = AppEnvironment.shared.store
        guard store.showAllDisplays, store.displayOrder == .physical, !store.preserveSystemSpaceNumbers else {
            return displays
        }
        return DisplayArrangement.sorted(
            displays,
            identifier: \.identifier,
            bounds: DisplayGeometry.bounds(forDisplayIdentifier:)
        )
    }

    /// The displays in the order macOS numbers their Desktops: CGS order, or
    /// screen order when the user has chosen it because CGS order disagrees
    /// with Mission Control. Restarted numbering ignores display order, so
    /// the preference only applies to global numbers, matching the snapshot.
    @MainActor private static func systemOrdered(_ displays: [ManagedDisplay]) -> [ManagedDisplay] {
        let store = AppEnvironment.shared.store
        guard store.screenOrderNumbering, !store.localSpaceNumbers else {
            return displays
        }
        return DisplayArrangement.screenOrdered(
            displays,
            identifier: \.identifier,
            screenOrder: DisplayGeometry.screenOrder()
        )
    }

    private static func managedDisplays(connection: Int32) -> [ManagedDisplay] {
        guard let rawRef = CGSCopyManagedDisplaySpaces(connection),
              let raw = rawRef.takeRetainedValue() as? [[String: Any]]
        else {
            NSLog("SpaceSwitcher: failed to get managed display spaces")
            return []
        }
        return raw.compactMap(ManagedDisplay.init(dict:))
    }

    /// A pure routing decision kept separate from event posting so
    /// multi-display numbering can be covered without changing the test
    /// runner's active Space.
    enum SwitchTarget {
        case id(Int)
        case local(Int, onDisplay: String? = nil)
        case global(Int)

        func space(in displays: [ManagedDisplay], receivingDisplayID: String) -> ManagedSpace? {
            switch self {
            case let .id(id):
                return displays.lazy.compactMap { $0.spaces.first { $0.id == id } }.first
            case let .local(position, displayID):
                guard let display = displays.first(where: { $0.identifier == (displayID ?? receivingDisplayID) }),
                      position > 0, position <= display.spaces.count
                else {
                    return nil
                }
                return display.spaces[position - 1]
            case let .global(number):
                guard (1 ... HotKey.maxDesktops).contains(number) else {
                    return nil
                }
                return displays.lazy.flatMap(\.spaces).lazy.filter { !$0.isFullscreen }.dropFirst(number - 1).first
            }
        }
    }

    enum DesktopSwitchRoute: Equatable {
        case alreadyVisible
        case focusedDisplay(spaceID: Int)
        case fullscreen(spaceID: Int)
        case activeDisplay(spaceID: Int)
        case otherDisplay(hotKey: CGSSymbolicHotKey)
        case targetedGesture(displayID: String, spaceID: Int, location: CGPoint)
    }

    /// `displays` is in the order the menu bar numbers Desktops, which the
    /// display order preference can reorder. `cgsDisplays` stays in macOS's
    /// numbering order for the cross-display route, whose symbolic hotkey
    /// addresses that numbering; empty means the two orders are the same.
    static func desktopSwitchRoute(
        to target: SwitchTarget,
        activeDisplayID: String,
        focusedDisplayID: String? = nil,
        displays: [ManagedDisplay],
        cgsDisplays: [ManagedDisplay] = [],
        predictedIndex: (ManagedDisplay) -> Int? = { _ in nil },
        gestureBounds: (String) -> CGRect? = { _ in nil }
    ) -> DesktopSwitchRoute? {
        guard let space = target.space(in: displays, receivingDisplayID: activeDisplayID),
              let display = displays.first(where: { $0.spaces.contains { $0.id == space.id } })
        else {
            return nil
        }
        let currentSpaceID = display.currentSpaceID(predictedIndex: predictedIndex(display))
        if case let .local(_, explicitDisplay) = target {
            if explicitDisplay != nil, currentSpaceID == space.id {
                return .alreadyVisible
            }
            if space.isFullscreen {
                return .fullscreen(spaceID: space.id)
            }
        }
        let focused = display.identifier == "Main" || display.identifier == (focusedDisplayID ?? activeDisplayID)
        if display.identifier == activeDisplayID,
           focused || currentSpaceID != space.id || space.isFullscreen
        {
            return .activeDisplay(spaceID: space.id)
        }
        guard !space.isFullscreen else {
            return nil
        }
        // An already-visible Desktop still needs the native shortcut to focus its display.
        if display.identifier != activeDisplayID, currentSpaceID != space.id,
           let center = gestureCenter(in: gestureBounds(display.identifier))
        {
            return .targetedGesture(displayID: display.identifier, spaceID: space.id, location: center)
        }
        if focused {
            return .focusedDisplay(spaceID: space.id)
        }
        guard let number = desktopNumber(forSpaceID: space.id, displays: cgsDisplays.isEmpty ? displays : cgsDisplays),
              number <= HotKey.maxDesktops
        else {
            return nil
        }
        return .otherDisplay(hotKey: HotKey.firstDesktop + CGSSymbolicHotKey(number - 1))
    }

    private static func gestureCenter(in bounds: CGRect?) -> CGPoint? {
        guard let bounds, !bounds.isEmpty, !bounds.isInfinite else {
            return nil
        }
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    // MARK: - Window Moves

    /// Once Dock releases the window, Send can swipe back. Target the
    /// original display even if the pointer has since moved to another one.
    @MainActor static func swipeBackAfterSend(from target: Int, to origin: Int) -> Bool {
        guard !requiresClassicPath() else {
            return false
        }
        let connection = _CGSDefaultConnection()
        guard let display = managedDisplays(connection: connection).first(where: { $0.currentSpaceID == target }),
              display.spaces.contains(where: { $0.id == origin && !$0.isFullscreen }),
              prediction(for: display) == nil
        else {
            return false
        }
        let location = gestureCenter(in: DisplayGeometry.bounds(forDisplayIdentifier: display.identifier))
        guard location != nil || display.identifier == "Main" else {
            return false
        }
        fullscreenActivation.cancel()
        return switchToSpace(id: origin, on: display, classic: false, connection: connection, gestureLocation: location)
    }

    /// Dock carries dragged windows only on keyboard switches. Look up the
    /// shortcut again on return in case Mission Control reordered Desktops.
    @MainActor static func switchForWindowMove(from origin: Int, to target: Int) -> Bool {
        let displays = systemOrdered(managedDisplays(connection: _CGSDefaultConnection()))
        guard let hotKey = windowMoveHotKey(
            from: origin,
            to: target,
            displays: displays,
            focusedDisplay: CGSDisplaySpaceProvider().copyActiveMenuBarDisplayIdentifier()
        ), postHotKey(hotKey) else {
            return false
        }
        // A second Send can revisit the same Desktop while the return
        // swipe is still being watched for a bounce.
        if let display = displays.first(where: { $0.currentSpaceID == origin }) {
            gestureSwitches[display.identifier] = nil
        }
        return true
    }

    static func windowMoveHotKey(
        from origin: Int, to target: Int, displays: [ManagedDisplay], focusedDisplay: String?
    ) -> CGSSymbolicHotKey? {
        guard let display = displays.first(where: { $0.currentSpaceID == origin }),
              let start = display.spaces.firstIndex(where: { $0.id == origin }),
              let end = display.spaces.firstIndex(where: { $0.id == target && !$0.isFullscreen }),
              start != end
        else {
            return nil
        }
        // A return swipe can stall on a fullscreen Space. The window has
        // already been released, so only the destination needs a shortcut.
        let source = desktopNumber(forSpaceID: origin, displays: displays)
        if let number = desktopNumber(forSpaceID: target, displays: displays), number <= HotKey.maxDesktops,
           display.spaces[start].isFullscreen || (source ?? Int.max) <= HotKey.maxDesktops
        {
            return HotKey.firstDesktop + CGSSymbolicHotKey(number - 1)
        }
        // Arrow shortcuts act on the focused display. A sequence of arrows
        // could leave the window on an intermediate Space.
        guard abs(end - start) == 1, display.identifier == focusedDisplay || display.identifier == "Main" else {
            return nil
        }
        return end > start ? HotKey.moveRight : HotKey.moveLeft
    }

    @MainActor static func restoreForwardedHotKeys() {
        forwardedHotKeys.restore()
    }

    // MARK: - Classic Switching

    /// Whether the user prefers classic hotkey switching over instant gestures.
    /// Classic switching simulates the Mission Control keyboard shortcuts, so
    /// it keeps the slide animation.
    @MainActor private static var usesClassicSwitching: Bool {
        AppEnvironment.shared.store.classicSpaceSwitching
    }

    /// macOS 27 validates synthetic dock swipes against an IOHID payload.
    /// Earlier releases must keep posting the original plain events.
    private nonisolated static let requiresIOHIDPayload =
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

    /// The extra system gesture requirement is part of the macOS 27 event
    /// path only. Older releases retain their established switching behavior.
    nonisolated static var requiresSpaceSwipeGestureSetting: Bool {
        requiresIOHIDPayload
    }

    /// Whether macOS has either horizontal three- or four-finger Space swipe
    /// configured for a built-in/Bluetooth trackpad. Direct defaults writes
    /// are insufficient because they do not update Dock's live HID state.
    static var spaceSwipeGestureSettingEnabled: Bool {
        guard requiresSpaceSwipeGestureSetting else {
            return true
        }

        let domains = [
            "com.apple.AppleMultitouchTrackpad",
            "com.apple.driver.AppleBluetoothMultitouch.trackpad",
        ]
        let deviceKeys = [
            "TrackpadThreeFingerHorizSwipeGesture",
            "TrackpadFourFingerHorizSwipeGesture",
        ]
        var values: [Int?] = domains.flatMap { domain in
            deviceKeys.map { key in
                preferenceInt(key: key, applicationID: domain as CFString, host: kCFPreferencesAnyHost)
            }
        }
        values.append(preferenceInt(
            key: "com.apple.trackpad.threeFingerHorizSwipeGesture",
            applicationID: kCFPreferencesAnyApplication,
            host: kCFPreferencesCurrentHost
        ))
        values.append(preferenceInt(
            key: "com.apple.trackpad.fourFingerHorizSwipeGesture",
            applicationID: kCFPreferencesAnyApplication,
            host: kCFPreferencesCurrentHost
        ))
        return hasEnabledSpaceSwipeGesture(values)
    }

    static func hasEnabledSpaceSwipeGesture(_ values: [Int?]) -> Bool {
        values.contains { ($0 ?? 0) != 0 }
    }

    /// Uses the same private preference backend as Trackpad settings to make
    /// the macOS 27 gesture recognizer live immediately. A direct defaults
    /// write changes the plist but does not update Dock or the HID service.
    @MainActor static func enableSpaceSwipeGestureSetting() -> Bool {
        guard requiresSpaceSwipeGestureSetting else {
            return true
        }

        let path = "/System/Library/PrivateFrameworks/PreferencePanesSupport.framework/PreferencePanesSupport"
        guard dlopen(path, RTLD_NOW | RTLD_LOCAL) != nil,
              let backendClass = NSClassFromString("MTTGestureBackEnd") as? NSObject.Type
        else {
            return false
        }

        let sharedSelector = NSSelectorFromString("sharedInstance")
        guard backendClass.responds(to: sharedSelector),
              let backend = backendClass.perform(sharedSelector)?.takeUnretainedValue() as? NSObject
        else {
            return false
        }

        let cloudSelector = NSSelectorFromString("setShouldSyncChangesToCloud:")
        if backend.responds(to: cloudSelector) {
            typealias BoolSetter = @convention(c) (AnyObject, Selector, Bool) -> Void
            let setter = unsafeBitCast(backend.method(for: cloudSelector), to: BoolSetter.self)
            setter(backend, cloudSelector, false)
        }

        let swipeSelector = NSSelectorFromString("setFourFingerHorizSwipe:")
        guard backend.responds(to: swipeSelector) else {
            return false
        }
        typealias IntegerSetter = @convention(c) (AnyObject, Selector, Int) -> Void
        let setter = unsafeBitCast(backend.method(for: swipeSelector), to: IntegerSetter.self)
        setter(backend, swipeSelector, 2)
        return spaceSwipeGestureSettingEnabled
    }

    private static func preferenceInt(key: String, applicationID: CFString, host: CFString) -> Int? {
        let value = CFPreferencesCopyValue(
            key as CFString,
            applicationID,
            kCFPreferencesCurrentUser,
            host
        )
        return (value as? NSNumber)?.intValue
    }

    /// Whether the next switch must take the classic hotkey route. A held
    /// mouse button means the WindowServer is tracking a drag, which swallows
    /// synthetic swipe gestures without any failure signal, so instant
    /// switching falls back to the Mission Control shortcuts until the
    /// button is released. Key events still get delivered during a drag,
    /// and the switch carries the held window to the target Space. A session
    /// whose gesture switches bounced stays on the classic route throughout.
    @MainActor static func requiresClassicPath(fromStatusItemClick: Bool = false) -> Bool {
        let heldButtonIsDrag = heldButtonRequiresClassicPath(
            buttonIsPressed: NSEvent.pressedMouseButtons != 0,
            fromStatusItemClick: fromStatusItemClick,
            requiresIOHIDPayload: requiresIOHIDPayload
        )
        return !switchesInstantly || heldButtonIsDrag
    }

    /// On macOS 27 the status item's mouse-up action can run before AppKit's
    /// global pressed-button state clears. Earlier releases retain the exact
    /// historical behavior, and every non-status-item switch still treats a
    /// held button as a window drag.
    static func heldButtonRequiresClassicPath(
        buttonIsPressed: Bool,
        fromStatusItemClick: Bool,
        requiresIOHIDPayload: Bool
    ) -> Bool {
        buttonIsPressed && !(requiresIOHIDPayload && fromStatusItemClick)
    }

    /// Posts one switch step left or right using the route the caller
    /// resolved, so the posted mechanism always matches what was recorded.
    @MainActor private static func postStep(goRight: Bool, velocity: Double, classic: Bool) -> Bool {
        if classic {
            return postHotKey(goRight ? HotKey.moveRight : HotKey.moveLeft)
        }
        return postSwipeGesture(goRight: goRight, velocity: velocity)
    }

    /// Switches via the "Switch to Desktop N" shortcut when the target has
    /// one, stepping with the arrow shortcuts otherwise (fullscreen Spaces
    /// and Desktops beyond 16 have no numbered shortcut).
    @MainActor private static func classicSwitch(
        toSpaceID targetSpaceID: Int,
        goRight: Bool,
        steps: Int,
        connection: Int32
    ) -> Bool {
        if let number = desktopNumber(forSpaceID: targetSpaceID, connection: connection),
           number <= HotKey.maxDesktops
        {
            return postHotKey(HotKey.firstDesktop + CGSSymbolicHotKey(number - 1))
        }
        for _ in 0 ..< steps {
            guard postHotKey(goRight ? HotKey.moveRight : HotKey.moveLeft) else {
                return false
            }
        }
        return true
    }

    @MainActor private static func desktopNumber(forSpaceID spaceID: Int, connection: Int32) -> Int? {
        desktopNumber(forSpaceID: spaceID, displays: systemOrdered(managedDisplays(connection: connection)))
    }

    /// The 1-based Mission Control Desktop number for a space ID, counting
    /// regular Spaces across every display, or nil for fullscreen Spaces.
    /// Callers pass displays in `systemOrdered` order: this number addresses
    /// macOS's own numbering rather than the menu bar's.
    static func desktopNumber(forSpaceID spaceID: Int, displays: [ManagedDisplay]) -> Int? {
        var number = 0
        for display in displays {
            for space in display.spaces {
                if space.isFullscreen {
                    if space.id == spaceID {
                        return nil
                    }
                    continue
                }
                number += 1
                if space.id == spaceID {
                    return number
                }
            }
        }
        return nil
    }

    @MainActor private static let forwardedHotKeys = ForwardedHotKeys()

    /// Posts the key event pair for a symbolic hotkey, enabling the hotkey
    /// first if the user has it switched off in System Settings.
    @MainActor private static func postHotKey(_ hotKey: CGSSymbolicHotKey) -> Bool {
        var keyCode: CGKeyCode = 0
        var flags: CGSModifierFlags = 0
        guard CGSGetSymbolicHotKeyValue(hotKey, nil, &keyCode, &flags) == .success else {
            NSLog("SpaceSwitcher: failed to get hot key value for %d", Int(hotKey))
            return false
        }

        guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        else {
            NSLog("SpaceSwitcher: failed to create key events for hot key %d", Int(hotKey))
            return false
        }

        // AppKit supplies Fn on navigation and function keys even when the
        // underlying event has no modifiers. Observe that before setting the posted flags.
        keyDown.flags = []
        guard let unmodified = NSEvent(cgEvent: keyDown) else {
            return false
        }
        let bindings = HotkeyCenter.enabledBindings(for: unmodified, flags: flags)
        return forwardedHotKeys.post(hotKey, suspending: bindings, systemEnabled: CGSIsSymbolicHotKeyEnabled(hotKey)) {
            keyDown.flags = CGEventFlags(rawValue: UInt64(flags))
            keyDown.post(tap: .cghidEventTap)
            keyUp.flags = []
            keyUp.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Gesture Posting

    /// Posts a single synthetic dock-swipe gesture that moves one space left or right.
    /// All three phases (began, changed, ended) are required - with only two,
    /// switching does not work while Mission Control is open.
    static func postSwipeGesture(
        goRight: Bool,
        velocity: Double,
        at location: CGPoint? = nil,
        usesHIDPayload: Bool = requiresIOHIDPayload,
        post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }
    ) -> Bool {
        // Only HID-backed swipes follow the Natural scrolling preference.
        let direction = usesHIDPayload ? augmentedSwipeGoesRight(
            requested: goRight, naturalScrollingEnabled: naturalScrollingEnabled
        ) : goRight
        let makeEvent = usesHIDPayload ? augmentedDockSwipe : dockSwipe
        for phase in [Phase.began, Phase.changed, Phase.ended] {
            guard let event = makeEvent(phase, direction, velocity) else {
                return false
            }
            if let location {
                event.location = location
            }
            post(event)
        }
        return true
    }

    /// Whether Natural scrolling is on. The key is absent until the user
    /// changes the setting, and the system default is on. A `defaults write`
    /// updates this plist without updating Dock's live state, so the two can
    /// disagree until the next login.
    private static var naturalScrollingEnabled: Bool {
        isNaturalScrollingEnabled(preferenceInt(
            key: "com.apple.swipescrolldirection",
            applicationID: kCFPreferencesAnyApplication,
            host: kCFPreferencesAnyHost
        ))
    }

    static func isNaturalScrollingEnabled(_ value: Int?) -> Bool {
        (value ?? 1) != 0
    }

    /// The direction to post for a HID-backed swipe. Dock reverses those
    /// swipes when Natural scrolling is off, so the posted direction is
    /// flipped to land on the requested Space.
    static func augmentedSwipeGoesRight(requested goRight: Bool, naturalScrollingEnabled: Bool) -> Bool {
        naturalScrollingEnabled ? goRight : !goRight
    }

    // MARK: - Trackpad Swipes

    static let gestureEventMask = CGEventMask(1 << EventType.gesture | 1 << EventType.dockControl)

    /// What a horizontal swipe between Spaces reports, or nil for any other
    /// event. Motion is positive to the right whichever way scrolling goes.
    static func swipeReading(_ event: CGEvent) -> (phase: TrackpadSwipe.Phase, motion: Double)? {
        guard event.getIntegerValueField(Field.eventType) == EventType.dockControl,
              event.getIntegerValueField(Field.gestureHIDType) == hidTypeDockSwipe,
              event.getIntegerValueField(Field.gestureSwipeMotion) == horizontalMotion,
              let phase = TrackpadSwipe.Phase(rawValue: event.getIntegerValueField(Field.gesturePhase))
        else {
            return nil
        }
        let progress = event.getDoubleValueField(Field.gestureSwipeProgress)
        return (phase, progress == 0 ? event.getDoubleValueField(Field.gestureSwipeVelocityX) : progress)
    }

    static func accompaniesSwipe(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(Field.eventType) == EventType.gesture
    }

    /// The sides of the Space a swipe would leave that have another Space.
    static func swipeNeighbors() -> TrackpadSwipe.Neighbors? {
        let displays = managedDisplays(connection: _CGSDefaultConnection())
        let display = switchingDisplay(
            in: displays,
            classic: false,
            pointer: CGEvent(source: nil)?.location,
            focusedDisplay: CGSDisplaySpaceProvider().copyActiveMenuBarDisplayIdentifier(),
            bounds: DisplayGeometry.bounds(forDisplayIdentifier:)
        )
        return display.flatMap { swipeNeighbors(of: $0.currentSpaceID, in: $0.spaces.map(\.id)) }
    }

    static func swipeNeighbors(of spaceID: Int, in spaceIDs: [Int]) -> TrackpadSwipe.Neighbors? {
        guard let index = spaceIDs.firstIndex(of: spaceID) else {
            return nil
        }
        var neighbors: TrackpadSwipe.Neighbors = []
        if index > 0 {
            neighbors.insert(.left)
        }
        if index < spaceIDs.count - 1 {
            neighbors.insert(.right)
        }
        return neighbors
    }

    /// A copy of a swipe event that no longer moves anything. The Dock reads
    /// the motion from the HID payload, so clearing the fields is not enough.
    /// Nil when there is a payload that cannot be read, as it would still move.
    static func withoutMotion(_ event: CGEvent) -> CGEvent? {
        guard let serialized = event.data else {
            return nil
        }
        var bytes = Data(serialized as Data)
        guard clearPayloadMotion(in: &bytes) else {
            return nil
        }
        let copy = CGEvent(withDataAllocator: kCFAllocatorDefault, data: bytes as CFData)
        for field in [Field.gestureSwipeProgress, Field.gestureSwipeVelocityX, Field.gestureSwipeVelocityY] {
            copy?.setDoubleValueField(field, value: 0)
        }
        return copy
    }

    /// Finds the payload by its big-endian field number, then walks the HID
    /// events inside. False if the number is there but no payload fits it.
    static func clearPayloadMotion(in bytes: inout Data) -> Bool {
        let tag = Data([UInt8(Field.iohidPayload >> 8), UInt8(Field.iohidPayload & 0xFF)])
        var search = bytes.startIndex
        var isUnknown = false
        while let found = bytes.range(of: tag, in: search ..< bytes.endIndex) {
            search = found.lowerBound + 1
            isUnknown = true
            guard found.lowerBound >= bytes.startIndex + 2 else {
                continue
            }
            let size = Int(bytes[found.lowerBound - 2]) << 8 | Int(bytes[found.lowerBound - 1])
            let payload = found.upperBound ..< found.upperBound + size
            guard payload.upperBound <= bytes.endIndex else {
                continue
            }
            let motion = payloadMotion(in: bytes[payload])
            for range in motion {
                bytes.resetBytes(in: range)
            }
            if !motion.isEmpty {
                return true
            }
        }
        return !isUnknown
    }

    /// Where a payload stores progress and velocity, or nothing if it is not one.
    private static func payloadMotion(in payload: Data) -> [Range<Int>] {
        func value(at offset: Int) -> Int? {
            guard offset + 4 <= payload.endIndex else {
                return nil
            }
            return Int(payload[offset ..< offset + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        }
        typealias Header = IOHIDSystemQueueElementHeader
        guard let attributes = value(at: payload.startIndex + MemoryLayout<Header>.offset(of: \.attributeLength)!),
              let count = value(at: payload.startIndex + MemoryLayout<Header>.offset(of: \.eventCount)!)
        else {
            return []
        }
        var motion: [Range<Int>] = []
        var isSwipe = false
        var offset = payload.startIndex + MemoryLayout<Header>.size + attributes
        for _ in 0 ..< count {
            guard let size = value(at: offset), let type = value(at: offset + 4),
                  size >= MemoryLayout<IOHIDEventBase>.size, offset + size <= payload.endIndex
            else {
                return []
            }
            if type == IOHID.eventTypeFluidTouchGesture, size >= MemoryLayout<IOHIDFluidTouchGestureData>.size {
                let start = offset + MemoryLayout<IOHIDFluidTouchGestureData>.offset(of: \.swipeProgress)!
                motion.append(start ..< start + 4)
                isSwipe = true
            } else if type == IOHID.eventTypeVelocity, size >= MemoryLayout<IOHIDVelocityEventData>.size {
                let start = offset + MemoryLayout<IOHIDVelocityEventData>.offset(of: \.velocityX)!
                motion.append(start ..< start + 12)
            }
            offset += size
        }
        return isSwipe ? motion : []
    }

    // MARK: - Window Parking

    /// The foreground window ordered out before a synthetic switch leaves its
    /// Space, remembered so it can be restored when that Space becomes current.
    @MainActor private static var trackedWindow: (window: NSWindow, spaceID: Int)?

    /// macOS 27 strands the menu bar when a synthetic switch arrives on a
    /// Space whose frontmost window belongs to this accessory app. Removing
    /// that window from the ordering before the switch prevents the bad
    /// WindowServer state; lowering or deactivating it does not.
    @MainActor private static func parkKeyWindowIfNeeded(
        currentSpaceID: Int, gestureLocation: CGPoint? = nil
    ) {
        guard requiresIOHIDPayload,
              trackedWindow == nil,
              NSApp.isActive,
              let window = NSApp.keyWindow,
              window.isVisible
        else {
            return
        }
        if let gestureLocation {
            let screenNumber = NSDeviceDescriptionKey("NSScreenNumber")
            guard let screen = window.screen?.deviceDescription[screenNumber] as? CGDirectDisplayID,
                  CGDisplayBounds(screen).contains(gestureLocation)
            else {
                return
            }
        }
        window.orderOut(nil)
        trackedWindow = (window, currentSpaceID)
    }

    /// Restores only after AppState has applied a real snapshot for the
    /// window's owning Space. Later switches cannot cancel this ownership, so
    /// the window stays out of the ordering until that Space is visited again.
    @MainActor private static func restoreParkedWindowIfReady() {
        guard let tracked = trackedWindow else {
            return
        }
        let ownerIsCurrent = managedDisplays(connection: _CGSDefaultConnection())
            .contains { $0.currentSpaceID == tracked.spaceID }
        guard ownerIsCurrent else {
            return
        }
        trackedWindow = nil
        tracked.window.orderFront(nil)
    }

    private static func dockSwipe(phase: Int64, goRight: Bool, velocity: Double) -> CGEvent? {
        guard let event = CGEvent(source: nil) else {
            return nil
        }

        let progress = goRight ? swipeProgress : -swipeProgress
        let signedVelocity = goRight ? velocity : -velocity

        event.setIntegerValueField(Field.eventType, value: EventType.dockControl)
        event.setIntegerValueField(Field.gestureHIDType, value: hidTypeDockSwipe)
        event.setIntegerValueField(Field.gesturePhase, value: phase)
        event.setDoubleValueField(Field.gestureSwipeProgress, value: progress)
        event.setIntegerValueField(Field.gestureSwipeMotion, value: horizontalMotion)
        event.setDoubleValueField(Field.gestureSwipeVelocityX, value: signedVelocity)
        event.setDoubleValueField(Field.gestureSwipeVelocityY, value: signedVelocity)

        return event
    }

    // MARK: - macOS 27 IOHID Payload

    // Binary IOHID event layouts appended to the serialized CGEvent. These
    // are used only by the macOS 27 branch in `postSwipeGesture` above.

    private enum IOHID {
        static let eventTypeVelocity: UInt32 = 9
        static let eventTypeFluidTouchGesture: UInt32 = 23
        static let flavorDockPrimary: UInt16 = 3
    }

    private struct IOHIDEventBase {
        var size: UInt32
        var type: UInt32
        var options: UInt32
        var depth: UInt8
        var reserved: (UInt8, UInt8, UInt8)
    }

    private struct IOHIDFluidTouchGestureData {
        var base: IOHIDEventBase
        var positionX: Int32
        var positionY: Int32
        var positionZ: Int32
        var swipeMask: UInt32
        var gestureMotion: UInt16
        var gestureFlavor: UInt16
        var swipeProgress: Int32
    }

    private struct IOHIDVelocityEventData {
        var base: IOHIDEventBase
        var velocityX: Int32
        var velocityY: Int32
        var velocityZ: Int32
    }

    private struct IOHIDSystemQueueElementHeader {
        var timestamp: UInt64
        var senderID: UInt64
        var options: UInt32
        var attributeLength: UInt32
        var eventCount: UInt32
    }

    private static func augmentedDockSwipe(phase: Int64, goRight: Bool, velocity: Double) -> CGEvent? {
        guard let event = CGEvent(source: nil) else {
            return nil
        }

        let progress = goRight ? swipeProgress : -swipeProgress
        let signedVelocity = goRight ? velocity : -velocity

        event.setIntegerValueField(Field.eventType, value: EventType.dockControl)
        event.setIntegerValueField(Field.gestureHIDType, value: hidTypeDockSwipe)
        event.setIntegerValueField(Field.gesturePhase, value: phase)
        event.setDoubleValueField(Field.gestureSwipeProgress, value: progress)
        event.setIntegerValueField(Field.gestureSwipeMotion, value: horizontalMotion)
        event.setDoubleValueField(Field.gestureSwipeVelocityX, value: signedVelocity)
        event.setDoubleValueField(Field.gestureSwipeVelocityY, value: 0)
        event.setIntegerValueField(Field.gesturePhase2, value: phase)
        event.setDoubleValueField(Field.gestureFlavor, value: Double(IOHID.flavorDockPrimary))
        event.setDoubleValueField(Field.eventTimestamp, value: Double(mach_absolute_time()))
        event.setDoubleValueField(Field.gestureSwipePositionX, value: 0.1)

        return withIOHIDPayload(event, phase: phase, velocity: signedVelocity)
    }

    private static func withIOHIDPayload(_ event: CGEvent, phase: Int64, velocity: Double) -> CGEvent? {
        guard let serialized = event.data else {
            return nil
        }

        var bytes = serialized as Data
        guard bytes.starts(with: [0, 0, 0, 2]) else {
            return nil
        }
        let payload = iohidPayload(event: event, phase: phase, velocity: velocity)
        let size = UInt16(payload.count)
        bytes.append(UInt8(size >> 8))
        bytes.append(UInt8(size & 0xFF))
        bytes.append(UInt8(Field.iohidPayload >> 8))
        bytes.append(UInt8(Field.iohidPayload & 0xFF))
        bytes.append(payload)

        return CGEvent(withDataAllocator: kCFAllocatorDefault, data: bytes as CFData)
    }

    private static func iohidPayload(event: CGEvent, phase: Int64, velocity: Double) -> Data {
        let timestamp = event.timestamp != 0 ? event.timestamp : mach_absolute_time()
        let progress = event.getDoubleValueField(Field.gestureSwipeProgress)
        let positionX = event.getDoubleValueField(Field.gestureSwipePositionX)
        let positionY = event.getDoubleValueField(Field.gestureSwipePositionY)
        var data = Data()

        var header = IOHIDSystemQueueElementHeader(
            timestamp: timestamp,
            senderID: 0,
            options: 0,
            attributeLength: 0,
            eventCount: 2
        )
        withUnsafeBytes(of: &header) { data.append(contentsOf: $0) }

        var gesture = IOHIDFluidTouchGestureData(
            base: IOHIDEventBase(
                size: UInt32(MemoryLayout<IOHIDFluidTouchGestureData>.size),
                type: IOHID.eventTypeFluidTouchGesture,
                options: UInt32((phase & 0xFF) << 24),
                depth: 0,
                reserved: (0, 0, 0)
            ),
            positionX: fixedPoint(positionX),
            positionY: fixedPoint(positionY),
            positionZ: 0,
            swipeMask: 0,
            gestureMotion: UInt16(horizontalMotion),
            gestureFlavor: IOHID.flavorDockPrimary,
            swipeProgress: fixedPoint(-progress)
        )
        withUnsafeBytes(of: &gesture) { data.append(contentsOf: $0) }

        var velocityEvent = IOHIDVelocityEventData(
            base: IOHIDEventBase(
                size: UInt32(MemoryLayout<IOHIDVelocityEventData>.size),
                type: IOHID.eventTypeVelocity,
                options: 0,
                depth: 1,
                reserved: (0, 0, 0)
            ),
            velocityX: fixedPoint(-velocity),
            velocityY: 0,
            velocityZ: 0
        )
        withUnsafeBytes(of: &velocityEvent) { data.append(contentsOf: $0) }
        return data
    }

    private static func fixedPoint(_ value: Double) -> Int32 {
        let scaled = value * 65_536.0
        if scaled >= Double(Int32.max) {
            return Int32.max
        }
        if scaled <= Double(Int32.min) {
            return Int32.min
        }
        let fixed = Int32(scaled)
        if fixed == 0, value != 0 {
            return value > 0 ? 1 : -1
        }
        return fixed
    }

    // MARK: - Fullscreen Space Switching

    @MainActor private static let fullscreenActivation = FullscreenActivation()

    @MainActor static func selectFullscreenSpace(_ spaceID: Int, fromStatusItemClick: Bool = false) {
        let conn = _CGSDefaultConnection()
        let provider = CGSDisplaySpaceProvider()
        func step(on display: ManagedDisplay) -> Bool {
            let classic = requiresClassicPath(fromStatusItemClick: fromStatusItemClick)
            let current = display.currentSpaceID(predictedIndex: prediction(for: display))
            guard case let .step(location) = fullscreenSwitchRoute(
                displayID: display.identifier,
                alreadyCurrent: current == spaceID,
                bounds: provider.displayBounds(forIdentifier: display.identifier),
                pointer: CGEvent(source: nil)?.location,
                classic: classic,
                focusedDisplay: provider.copyActiveMenuBarDisplayIdentifier()
            ) else {
                return false
            }
            return switchToSpace(
                id: spaceID,
                on: display,
                classic: classic,
                connection: conn,
                gestureLocation: location
            )
        }

        func activate(on display: ManagedDisplay) -> Bool {
            let owners = display.spaces.first { $0.id == spaceID }?.tileOwners ?? []
            return focusFullscreenWindow(on: spaceID, owners: owners) || activateAppOnSpace(spaceID)
        }

        fullscreenActivation.select(
            target: spaceID,
            targetDisplay: {
                managedDisplays(connection: conn).first { display in
                    display.spaces.contains { $0.id == spaceID && $0.isFullscreen }
                }
            },
            step: step(on:),
            activate: activate(on:)
        ) { predictions.removeValue(forKey: $0.identifier) }
    }

    @MainActor private static func focusFullscreenWindow(on spaceID: Int, owners: [pid_t]) -> Bool {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let mover = SkyLightWindowMover()
        return focusFullscreenWindow(
            on: spaceID, owners: owners, windows: list, membership: mover.spaceIDs(forWindow:)
        ) { window in
            guard AXWindowRaiser().raise(window) else {
                return false
            }
            return NSRunningApplication(processIdentifier: window.ownerPID)?.activate(options: []) == true
        }
    }

    enum FullscreenSwitchRoute: Equatable {
        case step(at: CGPoint?)
        case activate
    }

    static func fullscreenSwitchRoute(
        displayID: String,
        alreadyCurrent: Bool,
        bounds: CGRect?,
        pointer: CGPoint?,
        classic: Bool,
        focusedDisplay: String?
    ) -> FullscreenSwitchRoute {
        // A shared Space spans every display.
        if displayID == "Main" {
            return .step(at: nil)
        }
        guard let bounds, let center = gestureCenter(in: bounds) else {
            return .activate
        }
        if let pointer, bounds.contains(pointer) {
            return !classic || focusedDisplay == displayID ? .step(at: nil) : .activate
        }
        // A swipe changes Spaces. Activate the window when the remote target is already visible.
        return classic || alreadyCurrent ? .activate : .step(at: center)
    }

    /// Two windows of the same application may occupy different fullscreen
    /// Spaces. Only raise a window belonging exclusively to this target.
    static func focusFullscreenWindow(
        on spaceID: Int,
        owners: [pid_t],
        windows: [[String: Any]],
        membership: (CGWindowID) -> [Int],
        focus: (FrontWindow) -> Bool
    ) -> Bool {
        let excluded = FullscreenSpaceOwners.excludedPIDs
        let candidates = windows.compactMap { info -> FrontWindow? in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  !excluded.contains(pid),
                  let id = info[kCGWindowNumber as String] as? CGWindowID
            else {
                return nil
            }
            return FrontWindow(id: id, ownerPID: pid)
        }
        // Stable sorting preserves front-to-back order when private tile
        // metadata is missing, incomplete or stale.
        let ordered = candidates.sorted {
            (owners.firstIndex(of: $0.ownerPID) ?? owners.count) < (owners.firstIndex(of: $1.ownerPID) ?? owners.count)
        }
        for window in ordered where membership(window.id) == [spaceID] {
            if focus(window) {
                return true
            }
        }
        return false
    }

    /// Returns whether an application accepted activation.
    static func activateAppOnSpace(_ spaceID: Int) -> Bool {
        let conn = _CGSDefaultConnection()

        // Get all windows
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            NSLog("SpaceSwitcher: failed to get window list")
            return false
        }

        // Check each app's windows (front-to-back order) against the target space
        for (pid, windows) in FullscreenSpaceOwners.candidates(in: windowList) {
            guard let spacesRef = SLSCopySpacesForWindows(conn, 0x7, windows as CFArray) else {
                continue
            }
            let spaces = spacesRef.takeRetainedValue() as? [Int] ?? []

            if spaces.contains(spaceID) {
                // Found an app with a window on the target space - activate it
                if let app = NSRunningApplication(processIdentifier: pid) {
                    let activated = app.activate(options: [])
                    if activated {
                        NSLog("SpaceSwitcher: activated \(app.localizedName ?? "app") for fullscreen space \(spaceID)")
                        return true
                    }
                }
            }
        }

        NSLog("SpaceSwitcher: no app found on space \(spaceID)")
        return false
    }
}

/// Tries the other switching method if the target display stays on its original Space.
@MainActor
final class FullscreenActivation {
    private(set) var pending: Task<Void, Never>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func select(
        target: Int,
        targetDisplay: @escaping () -> SpaceSwitcher.ManagedDisplay?,
        step: @escaping (SpaceSwitcher.ManagedDisplay) -> Bool,
        activate: @escaping (SpaceSwitcher.ManagedDisplay) -> Bool,
        delay: Duration = .milliseconds(750),
        onStall: @escaping (SpaceSwitcher.ManagedDisplay) -> Void = { _ in }
    ) {
        cancel()
        guard let origin = targetDisplay() else {
            return
        }
        let stepped = step(origin)
        let accepted = stepped || activate(origin)
        guard origin.currentSpaceID != target else {
            return
        }
        pending = Task {
            if accepted {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else {
                return
            }
            pending = nil
            if let display = targetDisplay(), display.identifier == origin.identifier,
               display.currentSpaceID == origin.currentSpaceID
            {
                onStall(display)
                if stepped {
                    _ = activate(display)
                } else {
                    _ = step(display)
                }
            }
        }
    }
}
