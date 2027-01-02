import AppKit
import os

// MARK: - TrackpadSwipe

/// Follows one horizontal trackpad swipe and decides what becomes of each of
/// its events. The first event says only that a swipe began, so it is held
/// back until the direction is known. A swipe towards a Space that exists is
/// swallowed and replaced with an instant switch. Any other goes to macOS
/// whole, starting with the event held back, so the edge still bounces.
struct TrackpadSwipe {
    enum Phase: Int64 {
        case began = 1
        case changed = 2
        case ended = 4
        case cancelled = 8

        var isFinal: Bool { self == .ended || self == .cancelled }
    }

    /// The sides with a Space to switch to.
    struct Neighbors: OptionSet {
        let rawValue: Int
        static let left = Self(rawValue: 1)
        static let right = Self(rawValue: 2)
    }

    enum Verdict: Equatable {
        /// Leave the event to macOS
        case pass
        /// Swallow the event, keeping it in case macOS needs it after all
        case hold
        case swallow
        /// Send the event held back, then leave this one to macOS
        case release
        /// Switch, and swallow the event
        case turn(right: Bool)
        /// Switch, and pass the event on without its motion
        case turnAndFinish(right: Bool)
        /// Pass the event on without its motion. The Dock waits for the end
        /// of a swipe even when it never saw the rest.
        case finish
    }

    private enum State {
        case idle, held(Neighbors), turned
    }

    /// How long touches are swallowed after the swipe last moved. The end of a
    /// swipe can go missing, and a pinch that follows must not go with it.
    static let captureTimeout: TimeInterval = 0.25

    private var state = State.idle
    private var lastEvent: TimeInterval = 0

    /// - Parameters:
    ///   - now: The time in seconds, on any clock that only goes forwards.
    ///   - motion: How far or how fast the fingers move, positive to the right.
    ///   - neighbors: Where the swipe may go, or nil to leave it to macOS.
    ///     Asked once, as the swipe begins.
    mutating func handle(
        _ phase: Phase, at now: TimeInterval, motion: Double, neighbors: () -> Neighbors?
    ) -> Verdict {
        lastEvent = now
        if phase == .began {
            guard let neighbors = neighbors(), !neighbors.isEmpty else {
                state = .idle
                return .pass
            }
            state = .held(neighbors)
            return .hold
        }
        defer {
            if phase.isFinal {
                state = .idle
            }
        }
        switch state {
        case .idle:
            return .pass
        case .turned:
            return phase.isFinal ? .finish : .swallow
        case let .held(neighbors):
            guard motion != 0, phase != .cancelled else {
                return phase.isFinal ? .release : .swallow
            }
            let right = motion > 0
            guard neighbors.contains(right ? .right : .left) else {
                state = .idle
                return .release
            }
            state = .turned
            return phase.isFinal ? .turnAndFinish(right: right) : .turn(right: right)
        }
    }

    /// Whether the touches that accompany a swipe should be swallowed with it.
    func capturesTouches(at now: TimeInterval) -> Bool {
        if case .idle = state { false } else { now - lastEvent < Self.captureTimeout }
    }
}

// MARK: - TrackpadSwipeTap

/// Replaces trackpad swipes between Spaces with instant switches. The tap sits
/// in the path of every gesture, so it runs on a thread of its own and the
/// switch itself is left to the main one.
final class TrackpadSwipeTap: Sendable {
    /// Before macOS 27 swipes have no payload to clear, and none were tested.
    static let minimumMacOS = 27

    static var isSupported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= minimumMacOS
    }

    private static let logger = Logger(subsystem: "io.gechr.WhichSpace", category: "TrackpadSwipes")

    /// The tap, and the run loop it is served from once its thread has started.
    private struct Connection {
        var port: CFMachPort?
        var runLoop: CFRunLoop?
    }

    private let connection = OSAllocatedUnfairLock(uncheckedState: Connection())
    private let onSwipe: @MainActor @Sendable (_ right: Bool) -> Void
    /// Both are accessed only by the tap thread.
    private nonisolated(unsafe) var swipe = TrackpadSwipe()
    private nonisolated(unsafe) var held: CGEvent?

    init(onSwipe: @escaping @MainActor @Sendable (_ right: Bool) -> Void) {
        self.onSwipe = onSwipe
    }

    func start() -> Bool {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: SpaceSwitcher.gestureEventMask,
            callback: { proxy, type, event, context in
                guard let context else {
                    return Unmanaged.passUnretained(event)
                }
                let owner = Unmanaged<TrackpadSwipeTap>.fromOpaque(context).takeUnretainedValue()
                return owner.handle(type, event: event, proxy: proxy)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Self.logger.error("Cannot create the event tap")
            return false
        }
        connection.withLockUnchecked { $0.port = tap }
        // Keep the callback context alive until the source has been removed.
        Thread.detachNewThread { [self] in
            Thread.current.qualityOfService = .userInteractive
            let isConnected = connection.withLockUnchecked {
                guard let port = $0.port, let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
                    return false
                }
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
                $0.runLoop = CFRunLoopGetCurrent()
                return true
            }
            // Returns at once if the tap has been stopped since, as that took
            // away the only source
            if isConnected {
                CFRunLoopRun()
            }
        }
        return true
    }

    func stop() {
        connection.withLockUnchecked {
            if let port = $0.port {
                CFMachPortInvalidate(port)
            }
            // A sleeping run loop does not notice that its source has gone
            if let runLoop = $0.runLoop {
                CFRunLoopStop(runLoop)
            }
            $0 = Connection()
        }
    }

    private func handle(_ type: CGEventType, event: CGEvent, proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        let unchanged = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The rest of the swipe may have gone past while the tap was off
            swipe = TrackpadSwipe()
            held = nil
            connection.withLockUnchecked {
                if let port = $0.port {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
            }
            return unchanged
        }
        // Events from the trackpad have no process behind them. Those posted
        // by WhichSpace or another app are already what their sender wants.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else {
            return unchanged
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard let reading = SpaceSwitcher.swipeReading(event) else {
            return swipe.capturesTouches(at: now) && SpaceSwitcher.accompaniesSwipe(event) ? nil : unchanged
        }
        switch swipe.handle(reading.phase, at: now, motion: reading.motion, neighbors: Self.neighbors) {
        case .pass:
            return unchanged
        case .hold:
            held = event.copy()
            guard held != nil else {
                // Without a copy to give back, macOS has to have it now
                swipe = TrackpadSwipe()
                return unchanged
            }
            return nil
        case .swallow:
            return nil
        case .release:
            held?.tapPostEvent(proxy)
            held = nil
            return unchanged
        case let .turn(right):
            turn(right: right)
            return nil
        case let .turnAndFinish(right):
            turn(right: right)
            return Self.finish(event)
        case .finish:
            return Self.finish(event)
        }
    }

    private func turn(right: Bool) {
        held = nil
        DispatchQueue.main.async { [onSwipe] in
            onSwipe(right)
        }
    }

    private static func finish(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        SpaceSwitcher.withoutMotion(event).map { Unmanaged.passRetained($0) }
    }

    /// Where a swipe beginning now may go, or nil when it belongs to macOS: a
    /// swipe in Mission Control moves between its Desktops, and one made while
    /// dragging carries the window along, which an instant switch cannot do.
    private static func neighbors() -> TrackpadSwipe.Neighbors? {
        guard !CGEventSource.buttonState(.combinedSessionState, button: .left), !isMissionControlOpen else {
            return nil
        }
        return SpaceSwitcher.swipeNeighbors()
    }

    private static var isMissionControlOpen: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            MissionControlLabels.isMissionControlLayer($0[kCGWindowLayer as String] as? Int)
                && $0[kCGWindowOwnerName as String] as? String == "WindowManager"
        }
    }
}
