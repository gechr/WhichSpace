import AppKit
import Testing
@testable import WhichSpace

@MainActor
struct SpaceHoverTests {
    private final class Pointer {
        var location = CGPoint.zero
        var changes: [Int?] = []
    }

    private let pointer = Pointer()

    /// Two Spaces side by side, 20 points wide each
    private func makeHover() -> SpaceHover {
        let pointer = pointer
        weak var hover: SpaceHover?
        let made = SpaceHover { point in
            guard point.x < 40 else {
                return nil
            }
            return point.x < 20 ? 41 : 48
        } pointer: {
            pointer.location
        } onChange: {
            pointer.changes.append(hover?.spaceID)
        }
        hover = made
        return made
    }

    @Test func followsThePointerBetweenSpaces() {
        let hover = makeHover()
        pointer.location.x = 5
        hover.update()
        pointer.location.x = 25
        hover.update()
        hover.clear()
        #expect(pointer.changes == [41, 48, nil])
    }

    @Test func movingWithinASpaceRedrawsNothing() {
        let hover = makeHover()
        for x in [21.0, 25, 39] {
            pointer.location.x = x
            hover.update()
        }
        #expect(pointer.changes == [48])
        hover.clear()
    }

    @Test func aMissedExitStillClears() async throws {
        let hover = makeHover()
        pointer.location.x = 5
        hover.update()
        #expect(hover.spaceID == 41)
        pointer.location.x = 500
        for _ in 0 ..< 100 where hover.spaceID != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(hover.spaceID == nil)
    }

    @Test func stoppingRemovesTheTrackingArea() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 22))
        let count = view.trackingAreas.count
        let hover = makeHover()
        hover.start(on: view)
        hover.start(on: view)
        #expect(view.trackingAreas.count == count + 1)
        hover.stop()
        #expect(view.trackingAreas.count == count)
    }
}
