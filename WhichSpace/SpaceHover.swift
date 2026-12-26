import AppKit

/// Follows the pointer over the menu bar icon and names the Space that a click
/// there would switch to, so the icon can brighten it.
@MainActor
final class SpaceHover: NSObject {
    /// macOS 27 hosts the status item out of process, so an exit event can be
    /// late or missing. While a Space is highlighted the pointer is checked at
    /// this interval instead of waiting for one.
    private static let checkInterval = Duration.milliseconds(100)

    /// The Space under the pointer, or nil when a click would not switch.
    private(set) var spaceID: Int?

    private let slotID: (CGPoint) -> Int?
    private let pointer: () -> CGPoint
    private let onChange: () -> Void
    private weak var view: NSView?
    private var trackingArea: NSTrackingArea?
    private var check: Task<Void, Never>?

    /// `slotID` resolves a screen point to the Space a click there switches to.
    init(
        slotID: @escaping (CGPoint) -> Int?,
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        onChange: @escaping () -> Void
    ) {
        self.slotID = slotID
        self.pointer = pointer
        self.onChange = onChange
    }

    func start(on view: NSView) {
        stop()
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self
        )
        view.addTrackingArea(area)
        self.view = view
        trackingArea = area
    }

    func stop() {
        if let trackingArea {
            view?.removeTrackingArea(trackingArea)
        }
        trackingArea = nil
        set(nil)
    }

    func update() {
        set(slotID(pointer()))
    }

    func clear() {
        set(nil)
    }

    @objc func mouseEntered(_: NSEvent) {
        update()
    }

    @objc func mouseMoved(_: NSEvent) {
        update()
    }

    /// The menu bar takes clicks up to the very edge of the screen, just past
    /// the tracked view, so an exit does not always mean leaving the Space.
    @objc func mouseExited(_: NSEvent) {
        update()
    }

    private func set(_ id: Int?) {
        guard id != spaceID else {
            return
        }
        spaceID = id
        onChange()
        guard id != nil else {
            check?.cancel()
            check = nil
            return
        }
        guard check == nil else {
            return
        }
        check = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.checkInterval)
                } catch {
                    return
                }
                self?.update()
            }
        }
    }
}
