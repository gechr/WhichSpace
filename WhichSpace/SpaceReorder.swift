import AppKit
import os
import QuartzCore

/// WindowServer indexes desktops within their display. Keep the others in
/// the snapshot so validation also catches a display change during a drag.
struct DesktopOrder: Equatable {
    private struct Group: Equatable {
        let active: Int
        let ids: [Int]
        let ordinary: Bool
    }

    private let others: [String: Group]
    let display: String
    let active: Int
    private(set) var ids: [Int]

    init?(_ displays: [NSDictionary], containing source: Int? = nil) {
        var seen = Set<Int>()
        var groups: [String: Group] = [:]
        var selected: String?
        for raw in displays {
            guard let name = raw["Display Identifier"] as? String, !name.isEmpty, groups[name] == nil,
                  let active = (raw["Current Space"] as? NSDictionary)?["ManagedSpaceID"] as? Int,
                  let spaces = raw["Spaces"] as? [[String: Any]]
            else {
                return nil
            }
            let ids = spaces.compactMap { $0["ManagedSpaceID"] as? Int }
            guard ids.count == spaces.count, ids.contains(active),
                  ids.allSatisfy({ $0 > 0 && seen.insert($0).inserted })
            else {
                return nil
            }
            let ordinary = spaces.allSatisfy { $0["type"] as? Int == 0 && $0["TileLayoutManager"] == nil }
            groups[name] = Group(active: active, ids: ids, ordinary: ordinary)
            if source.map(ids.contains) ?? (displays.count == 1) {
                selected = name
            }
        }
        guard let selected, let group = groups.removeValue(forKey: selected), group.ordinary, group.ids.count > 1 else {
            return nil
        }
        display = selected
        active = group.active
        ids = group.ids
        others = groups
    }

    func moving(_ source: Int, onto target: Int) -> Self? {
        guard let from = ids.firstIndex(of: source), let to = ids.firstIndex(of: target), from != to else {
            return nil
        }
        var result = self
        result.ids.remove(at: from)
        // The destination is a final index. This inserts after the target
        // going right and before it going left.
        result.ids.insert(source, at: to)
        return result
    }

    /// Whether macOS shows the desktops in this order. The user can switch,
    /// add or close a Space before the move is confirmed, and none of those
    /// means it failed.
    func isConfirmed(by actual: Self?) -> Bool {
        guard let actual, actual.display == display else {
            return false
        }
        return actual.ids.filter(ids.contains) == ids.filter(actual.ids.contains)
    }
}

struct DesktopDrag {
    private static let threshold = 6.0
    /// How far past the menu bar the pointer can drift without cancelling.
    static let slack = 20.0
    let order: DesktopOrder
    let layout: StatusBarLayout
    let span: ClosedRange<Double>
    let source: StatusBarIconSlot
    let start: Double
    private(set) var dragged = false

    init?(order: DesktopOrder, layout: StatusBarLayout, start: Double, flags: NSEvent.ModifierFlags) {
        let visible = layout.slots.filter { order.ids.contains($0.spaceID) }
        let ids = visible.map(\.spaceID)
        guard flags.isDisjoint(with: [.command, .control, .option, .shift]),
              visible.count > 1, let first = visible.first, let last = visible.last,
              order.ids.filter(ids.contains) == ids,
              layout.slots.filter({ $0.startX >= first.startX && $0.startX <= last.startX }) == visible,
              let slot = layout.slot(at: start), visible.contains(slot), slot.targetSpace != nil
        else {
            return nil
        }
        self.order = order
        self.layout = layout
        span = first.startX ... last.startX + last.width
        self.start = start
        source = slot
    }

    static func isInMenuBar(y: Double, bounds: CGRect) -> Bool {
        (bounds.minY - slack ... bounds.maxY + slack).contains(y)
    }

    mutating func track(x: Double, inMenuBar: Bool) -> StatusBarIconSlot? {
        dragged = dragged || abs(x - start) >= Self.threshold
        // A horizontal overshoot still targets the end desktop. Slide
        // down out of the menu bar to cancel instead.
        let clamped = min(max(x, span.lowerBound), span.upperBound)
        guard dragged, inMenuBar, let target = layout.slot(at: clamped),
              target.spaceID != source.spaceID, target.targetSpace != nil, order.ids.contains(target.spaceID)
        else {
            return nil
        }
        return target
    }
}

/// Only the drawing offsets move. Hit testing stays in the original
/// layout, including when a wide label passes several narrow ones.
struct DesktopSlide {
    static let duration = 0.14
    let source: StatusBarIconSlot
    let slots: [StatusBarIconSlot]
    let span: ClosedRange<Double>
    let targetID: Int?
    let started: TimeInterval
    let initial: [Double]
    let destination: [Double]
    let pointerOffset: Double

    init(press: DesktopDrag, target: StatusBarIconSlot?, x: Double, previous: Self?, now: TimeInterval) {
        let origin = press.source
        let end = target?.startX ?? origin.startX
        source = origin
        span = press.span
        slots = press.layout.slots.filter { press.order.ids.contains($0.spaceID) }
        pointerOffset = min(
            max(x - press.start, press.span.lowerBound - origin.startX),
            press.span.upperBound - origin.startX - origin.width
        )
        targetID = target?.spaceID
        if let previous, previous.targetID == targetID {
            started = previous.started
            initial = previous.initial
            destination = previous.destination
            return
        }
        started = now
        initial = previous?.offsets(at: now) ?? Array(repeating: 0, count: slots.count)
        destination = slots.map { slot in
            if slot.startX > origin.startX, slot.startX <= end {
                return -origin.width
            }
            if slot.startX < origin.startX, slot.startX >= end {
                return origin.width
            }
            return 0
        }
    }

    func offsets(at now: TimeInterval) -> [Double] {
        let remaining = 1 - min(1, max(0, (now - started) / Self.duration))
        return zip(initial, destination).map { start, end in
            end + (start - end) * remaining * remaining * remaining
        }
    }
}

/// The button is inset vertically, but AppKit accepts clicks across the entire
/// menu bar, including the exact top edge (excluded by CGRect.contains).
struct ReorderHitArea {
    let frame: CGRect

    init(icon: CGRect, screen: CGRect) {
        let inset = max(0, screen.maxY - icon.maxY)
        frame = icon.insetBy(dx: 0, dy: -inset)
    }

    func contains(_ point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }
}

/// A session tap sits in the path of every app's clicks. Keep it off the main
/// run loop, and consult AppKit only for a possible press on our status item.
final class ReorderEventTap: Sendable {
    private let areas = OSAllocatedUnfairLock(initialState: [ReorderHitArea]())
    private let port = OSAllocatedUnfairLock<CFMachPort?>(uncheckedState: nil)
    private let controller: @MainActor @Sendable () -> SpaceReorder?
    /// Accessed only by the tap thread.
    private nonisolated(unsafe) var capturing = false

    init(controller: SpaceReorder) {
        self.controller = { [weak controller] in controller }
    }

    func update(_ targets: [ReorderHitArea]) {
        areas.withLock { $0 = targets }
    }

    func start() -> Bool {
        let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(CGEventMask(0)) {
            $0 | (1 << $1.rawValue)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else {
                    return Unmanaged.passUnretained(event)
                }
                let owner = Unmanaged<ReorderEventTap>.fromOpaque(context).takeUnretainedValue()
                return owner.capture(type, event: event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }
        port.withLockUnchecked { $0 = tap }
        // Keep the callback context alive until the source has been removed.
        Thread.detachNewThread { [self] in
            Thread.current.qualityOfService = .userInteractive
            guard let source = port.withLockUnchecked({ $0.flatMap { CFMachPortCreateRunLoopSource(nil, $0, 0) } })
            else {
                return
            }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
            CFRunLoopRun()
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .defaultMode)
        }
        return true
    }

    func stop() {
        port.withLockUnchecked {
            if let tap = $0 {
                CFMachPortInvalidate(tap)
                $0 = nil
            }
        }
    }

    private func capture(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            capturing = false
            DispatchQueue.main.async { [controller] in controller()?.cancelPress() }
            port.withLockUnchecked {
                if let tap = $0 {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
            return false
        }
        let point = event.unflippedLocation
        let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        if type == .leftMouseDown {
            capturing = begin(at: point, flags: flags)
            return capturing
        }
        guard capturing else {
            return false
        }
        if type == .leftMouseUp {
            capturing = false
        }
        DispatchQueue.main.async { [controller] in
            controller()?.continuePress(type, at: point, flags: flags)
        }
        return true
    }

    func begin(at point: CGPoint, flags: NSEvent.ModifierFlags) -> Bool {
        guard flags.isDisjoint(with: [.command, .control, .option, .shift]),
              areas.withLock({ $0.contains { $0.contains(point) } })
        else {
            return false
        }
        // Fail open if AppKit is busy. A late reply must never start a drag
        // for a press that has already gone to the system.
        enum Reply { case pending, accepted, expired }
        let reply = OSAllocatedUnfairLock(initialState: Reply.pending)
        let ready = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [controller] in
            defer { ready.signal() }
            guard reply.withLock({ $0 == .pending }), let owner = controller(),
                  let press = owner.preparePress(at: point, flags: flags)
            else {
                return
            }
            let accepted = reply.withLock {
                if $0 == .pending { $0 = .accepted }
                return $0 == .accepted
            }
            if accepted {
                owner.beginPress(press)
            }
        }
        _ = ready.wait(timeout: .now() + .milliseconds(50))
        return reply.withLock {
            if $0 == .pending { $0 = .expired }
            return $0 == .accepted
        }
    }
}

@MainActor
final class SpaceReorder: NSObject {
    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "SpaceReorder")
    private let read: (Int) -> DesktopOrder?
    private let move: (Int, String, Int) -> Bool
    private let appState: AppState
    private var drag: DesktopDrag?
    private var pressArea = CGRect.zero
    private weak var button: NSStatusBarButton?
    private var tap: ReorderEventTap?
    private var onPress: (() -> Void)?
    private var onClick: ((Double) -> Void)?
    private var slide: DesktopSlide?
    private var artwork: NSImage?
    private var animation: Task<Void, Never>?
    /// Whether the icons are still enough to press one
    var takesPress: () -> Bool = { true }
    private(set) var disabled = false
    private(set) var verifying = false
    var isPressed: Bool { drag != nil }
    var isDragging: Bool { drag?.dragged == true }

    init(appState: AppState, read: @escaping (Int) -> DesktopOrder?, move: @escaping (Int, String, Int) -> Bool) {
        self.appState = appState
        self.read = read
        self.move = move
    }

    static func install(
        on button: NSStatusBarButton,
        appState: AppState,
        onPress: @escaping () -> Void,
        onClick: @escaping (Double) -> Void
    ) -> SpaceReorder? {
        guard #available(macOS 27, *), WSCanReorderDesktop(), Accessibility.canSwitchSpaces else {
            return nil
        }
        let controller = SpaceReorder(appState: appState) { source in
            DesktopOrder(CGSDisplaySpaceProvider().copyManagedDisplaySpaces() ?? [], containing: source)
        } move: { source, display, index in
            WSReorderDesktop(UInt64(source), display as CFString, UInt32(index))
        }
        controller.button = button
        controller.onPress = onPress
        controller.onClick = onClick
        let tap = ReorderEventTap(controller: controller)
        guard tap.start() else {
            return nil
        }
        controller.tap = tap
        let center = NotificationCenter.default
        for name in [
            NSWindow.didMoveNotification,
            NSWindow.didResizeNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ] {
            center.addObserver(controller, selector: #selector(updateHitAreas), name: name, object: button.window)
        }
        center.addObserver(
            controller,
            selector: #selector(updateHitAreas),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        controller.updateHitAreas()
        return controller
    }

    deinit {
        tap?.stop()
    }

    func stop() {
        tap?.stop()
        tap = nil
        cancelPress()
    }

    fileprivate func cancelPress() {
        drag = nil
        if let button {
            clearPreview(in: button)
        }
    }

    @objc func updateHitAreas(_: Notification? = nil) {
        guard let button, let window = button.window else {
            tap?.update([])
            return
        }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        tap?.update(NSScreen.screens.compactMap { screen in
            if screen.frame.intersects(icon) {
                return window.occlusionState.contains(.visible) ? ReorderHitArea(icon: icon, screen: screen.frame) : nil
            }
            // AppKit doesn't report the copied item's horizontal position.
            let height = NSStatusBar.system.thickness + 6
            let bar = CGRect(
                x: screen.frame.minX,
                y: screen.frame.maxY - height,
                width: screen.frame.width,
                height: height
            )
            return ReorderHitArea(icon: bar, screen: screen.frame)
        })
    }

    fileprivate func preparePress(at location: CGPoint, flags: NSEvent.ModifierFlags) -> (DesktopDrag, CGRect)? {
        guard tap != nil, !verifying, !disabled, takesPress(), NSApp.modalWindow == nil,
              appState.clicksSelectIndividualSpaces, let button, let window = button.window,
              let area = Self.hitFrame(at: location, button: button, window: window)
        else {
            return nil
        }
        let x = location.x - area.minX
        let layout = appState.statusBarLayout()
        guard let source = layout.slot(at: x), let order = read(source.spaceID),
              let press = DesktopDrag(order: order, layout: layout, start: x, flags: flags.union(NSEvent.modifierFlags))
        else {
            return nil
        }
        return (press, area)
    }

    fileprivate func beginPress(_ press: (DesktopDrag, CGRect)) {
        cancelPress()
        (drag, pressArea) = press
        onPress?()
    }

    fileprivate func continuePress(_ type: CGEventType, at location: CGPoint, flags: NSEvent.ModifierFlags) {
        guard let press = drag, let button else {
            return
        }
        let point = CGPoint(x: location.x - pressArea.minX, y: location.y - pressArea.minY)
        handle(type, press: press, point: point, flags: flags.union(NSEvent.modifierFlags), in: button)
    }

    /// macOS may report only the primary status window, even while a copy
    /// is visible on another screen. Resolve that copy only on mouse-down.
    static func hitFrame(at point: CGPoint, button: NSStatusBarButton, window: NSWindow) -> CGRect? {
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        guard let screen = NSScreen.screens.first(where: {
            point.x >= $0.frame.minX && point.x < $0.frame.maxX &&
                point.y <= $0.frame.maxY && point.y >= $0.frame.maxY - NSStatusBar.system.thickness - 6
        })
        else {
            return nil
        }
        if screen.frame.intersects(frame) {
            let area = ReorderHitArea(icon: frame, screen: screen.frame)
            return window.occlusionState.contains(.visible) && area.contains(point) ? area.frame : nil
        }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.02)
        let y = Float(CGDisplayBounds(CGMainDisplayID()).height - screen.frame.maxY + NSStatusBar.system.thickness / 2)
        func owns(_ x: Double) -> Bool {
            var hit: AXUIElement?
            var pid: pid_t = 0
            return AXUIElementCopyElementAtPosition(system, Float(x), y, &hit) == .success
                && hit.map { AXUIElementGetPid($0, &pid) == .success && pid == getpid() } == true
        }
        guard owns(point.x) else {
            return nil
        }
        // The AX element can describe the entire bar. Bound the contiguous
        // hit area belonging to this process and reject ambiguous matches.
        func edge(_ direction: Double) -> Double {
            var low: Double = 0
            var high = window.frame.width + 4
            while high - low > 0.5 {
                let mid = (low + high) / 2
                if owns(point.x + direction * mid) {
                    low = mid
                } else {
                    high = mid
                }
            }
            return point.x + direction * low
        }
        let left = edge(-1)
        let right = edge(1)
        guard abs(right - left - window.frame.width) <= 2 else {
            return nil
        }
        let x = left.rounded() + frame.minX - window.frame.minX
        let height = NSStatusBar.system.thickness
        return CGRect(x: x, y: screen.frame.maxY - height, width: frame.width, height: height)
    }

    private func handle(
        _ type: CGEventType,
        press: DesktopDrag,
        point: CGPoint,
        flags: NSEvent.ModifierFlags,
        in button: NSStatusBarButton
    ) {
        var press = press
        let bounds = CGRect(origin: .zero, size: pressArea.size)
        let inMenuBar = DesktopDrag.isInMenuBar(y: point.y, bounds: bounds)
        let target = press.track(x: point.x, inMenuBar: inMenuBar)
        drag = press
        if type == .leftMouseDragged {
            if press.dragged, inMenuBar {
                showPreview(press, target: target, x: point.x, in: button)
            } else {
                clearPreview(in: button)
            }
            return
        }
        drag = nil
        guard press.dragged else {
            if ReorderHitArea(icon: bounds, screen: bounds).contains(point), NSApp.modalWindow == nil,
               press.layout == appState.statusBarLayout()
            {
                // A menu or permission prompt must never run inside the tap.
                Task { [weak self] in self?.onClick?(press.start) }
            }
            return
        }
        guard let target, NSApp.modalWindow == nil, appState.clicksSelectIndividualSpaces,
              flags.isDisjoint(with: [.command, .control, .option, .shift]),
              press.layout == appState.statusBarLayout()
        else {
            clearPreview(in: button)
            Self.logger.info("Cancelled desktop drag (invalid drop or layout changed)")
            return
        }
        // Keep the preview in place until the new snapshot arrives.
        let landing = target.startX > press.source.startX
            ? target.startX + target.width - press.source.width : target.startX
        showPreview(press, target: target, x: press.start + landing - press.source.startX, in: button)
        Task {
            await commit(press, onto: target.spaceID)
            if drag == nil {
                clearPreview(in: button)
            }
        }
    }

    func commit(_ press: DesktopDrag, onto target: Int, interval: Duration = .milliseconds(50)) async {
        let source = press.source.spaceID
        guard !verifying, !disabled, press.dragged, !appState.spaceEditInProgress,
              !appState.isMovingWindow,
              let index = press.order.ids.firstIndex(of: target),
              let expected = press.order.moving(source, onto: target),
              read(source) == press.order
        else {
            Self.logger.info("Cancelled desktop reorder (busy or stale order)")
            return
        }
        verifying = true
        appState.spaceEditInProgress = true
        defer {
            appState.forceSpaceUpdate()
            appState.spaceEditInProgress = false
            verifying = false
        }
        Self.logger.info("Moving desktop \(source) to \(index), active \(expected.active)")
        if move(source, expected.display, index) {
            var matched = false
            for _ in 0 ..< 20 {
                try? await Task.sleep(for: interval)
                let confirmed = expected.isConfirmed(by: read(source))
                if confirmed, matched {
                    Self.logger.info("Desktop reorder confirmed at index \(index)")
                    return
                }
                matched = confirmed
            }
        }
        disabled = true
        let last = read(source)
        Self.logger.error("""
        Desktop reorder unconfirmed - disabled until relaunch. Expected \(String(describing: expected.ids)), \
        observed \(String(describing: last?.ids)), active \(String(describing: last?.active))
        """)
    }

    private func clearPreview(in button: NSStatusBarButton) {
        guard slide != nil else {
            return
        }
        animation?.cancel()
        animation = nil
        slide = nil
        artwork = nil
        redraw(button)
    }

    private func showPreview(
        _ press: DesktopDrag, target: StatusBarIconSlot?, x: Double, in button: NSStatusBarButton
    ) {
        let now = CACurrentMediaTime()
        let next = DesktopSlide(press: press, target: target, x: x, previous: slide, now: now)
        if artwork == nil {
            artwork = appState.statusBarIcon
        }
        slide = next
        redraw(button)
        guard animation == nil, next.started + DesktopSlide.duration > now else {
            return
        }
        animation = Task { [weak self, weak button] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(16))
                } catch {
                    return
                }
                guard let self, let button, let slide else {
                    return
                }
                redraw(button)
                if CACurrentMediaTime() >= slide.started + DesktopSlide.duration {
                    animation = nil
                    return
                }
            }
        }
    }

    private func redraw(_ button: NSStatusBarButton) {
        button.image = preview(appState.statusBarIcon)
        button.display()
        CATransaction.flush()
    }

    func preview(_ current: NSImage) -> NSImage {
        guard let slide, let icon = artwork else {
            return current
        }
        let size = icon.size
        let offsets = slide.offsets(at: CACurrentMediaTime())
        let image = NSImage(size: size, flipped: false) { bounds in
            // Only redraw the moving group. Keep other displays and separators intact.
            if slide.span.lowerBound > 0 || slide.span.upperBound < size.width {
                icon.draw(in: bounds)
                let width = slide.span.upperBound - slide.span.lowerBound
                NSRect(x: slide.span.lowerBound, y: 0, width: width, height: bounds.height).fill(using: .clear)
            }
            func draw(_ slot: StatusBarIconSlot, at offset: Double) {
                let rect = NSRect(x: slot.startX, y: 0, width: slot.width, height: bounds.height)
                icon.draw(in: rect.offsetBy(dx: offset, dy: 0), from: rect, operation: .sourceOver, fraction: 1)
            }
            for (slot, offset) in zip(slide.slots, offsets) where slot != slide.source {
                draw(slot, at: offset)
            }
            draw(slide.source, at: slide.pointerOffset)
            return true
        }
        image.isTemplate = icon.isTemplate
        return image
    }
}
