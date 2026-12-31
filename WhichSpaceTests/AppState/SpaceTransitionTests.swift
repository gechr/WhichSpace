import AppKit
import Testing
@testable import WhichSpace

@Suite("Space transition")
struct SpaceTransitionTests {
    private typealias Transition = SpaceTransition

    private func layout(_ spaces: [(id: Int, width: Double)], from start: Double = 0) -> StatusBarLayout {
        var x = start
        return StatusBarLayout(slots: spaces.map { space in
            defer { x += space.width }
            return StatusBarIconSlot(
                startX: x, width: space.width, label: "", targetSpace: space.id, spaceID: space.id
            )
        })
    }

    private func icon(_ width: Double) -> NSImage {
        NSImage(size: NSSize(width: width, height: 22), flipped: false) { _ in true }
    }

    @Test("a gap closes where its Space was, whatever the others' widths")
    func gapPositions() {
        let old = layout([(1, 24), (2, 60), (3, 24), (4, 30)])
        #expect(Transition.gaps(from: old, to: layout([(1, 24), (3, 24), (4, 30)])) == [
            Transition.Gap(source: 24, width: 60, position: 24),
        ])
        #expect(Transition.gaps(from: old, to: layout([(2, 60), (3, 24)])) == [
            Transition.Gap(source: 0, width: 24, position: 0),
            Transition.Gap(source: 108, width: 30, position: 84),
        ])
    }

    @Test("a Space next to a separator closes on its own side of it")
    func gapBesideSeparator() {
        /// Two displays, 12 points apart
        func layout(_ slots: [(id: Int, start: Double)]) -> StatusBarLayout {
            StatusBarLayout(slots: slots.map {
                StatusBarIconSlot(startX: $0.start, width: 24, label: "", targetSpace: $0.id, spaceID: $0.id)
            })
        }
        let wide = layout([(1, 0), (2, 36), (3, 60)])
        #expect(Transition.gaps(from: wide, to: layout([(1, 0), (3, 36)])) == [
            Transition.Gap(source: 36, width: 24, position: 36),
        ])
        // Losing a display takes its separator too, which is left alone
        #expect(Transition.gaps(from: wide, to: layout([(2, 0), (3, 24)])).isEmpty)
    }

    @Test("Spaces that change width as others leave are not animated")
    func changedWidths() {
        let wide = layout([(1, 24), (2, 24), (3, 30), (4, 24)])
        #expect(Transition.gaps(from: wide, to: layout([(1, 24), (3, 24), (4, 30)])).isEmpty)
    }

    @Test("the icon settles later where macOS goes on sliding it")
    func settling() throws {
        let wide = (icon(48), layout([(1, 24), (2, 24)]))
        let narrow = (icon(24), layout([(1, 24)]))
        let still = try #require(Transition(from: wide, to: narrow, now: 5, systemSlides: false))
        let sliding = try #require(Transition(from: wide, to: narrow, now: 5, systemSlides: true))
        #expect(still.settles == 5 + Transition.duration)
        #expect(sliding.settles > still.settles)
    }

    @Test("only Spaces leaving or joining is animated")
    func otherChanges() {
        let old = layout([(1, 24), (2, 24), (3, 24)])
        #expect(Transition.gaps(from: old, to: old).isEmpty)
        // Another display's Spaces, a new order, and no Spaces to show
        #expect(Transition.gaps(from: old, to: layout([(8, 24), (9, 24)])).isEmpty)
        #expect(Transition.gaps(from: old, to: layout([(3, 24), (1, 24)])).isEmpty)
        #expect(Transition.gaps(from: old, to: .empty).isEmpty)
    }

    @Test("the icon goes steadily from the old width to the new one", arguments: [false, true])
    func widths(opening: Bool) throws {
        let wide = (icon(72), layout([(1, 24), (2, 24), (3, 24)]))
        let narrow = (icon(48), layout([(1, 24), (3, 24)]))
        let transition = try #require(
            Transition(from: opening ? narrow : wide, to: opening ? wide : narrow, now: 10, systemSlides: false)
        )
        let widths = stride(from: 0, through: 1, by: 0.1).map {
            transition.image(at: 10 + $0 * Transition.duration).size.width
        }
        #expect(widths.first == (opening ? 48 : 72))
        #expect(widths.last == (opening ? 72 : 48))
        #expect(zip(widths, widths.dropFirst()).allSatisfy { opening ? $0 < $1 : $0 > $1 })
        #expect(!transition.isFinished(at: 10 + Transition.duration / 2))
        #expect(transition.isFinished(at: 10 + Transition.duration))
    }

    @Test("every width is a whole number of points from the final one", arguments: [48, 50.3], [false, true])
    func wholePointWidths(kept: Double, opening: Bool) throws {
        let wide = (icon(kept + 48), layout([(1, 24), (2, 24), (3, kept - 24), (4, 24)]))
        let narrow = (icon(kept), layout([(1, 24), (3, kept - 24)]))
        let transition = try #require(
            Transition(from: opening ? narrow : wide, to: opening ? wide : narrow, now: 0, systemSlides: false)
        )
        for part in stride(from: 0, through: 1, by: 0.01) {
            let change = transition.image(at: part * Transition.duration).size.width - kept
            #expect(abs(change - change.rounded()) < 0.001)
        }
    }

    @Test("where macOS slides the icon itself, it is full width as Spaces join and narrows as they leave")
    func followsSystemSlide() throws {
        let wide = (icon(72), layout([(1, 24), (2, 24), (3, 24)]))
        let narrow = (icon(48), layout([(1, 24), (3, 24)]))
        let joining = try #require(Transition(from: narrow, to: wide, now: 0, systemSlides: true))
        let leaving = try #require(Transition(from: wide, to: narrow, now: 0, systemSlides: true))
        #expect(joining.image(at: 0).size.width == 72)
        #expect(joining.image(at: Transition.duration / 2).size.width == 72)
        #expect(leaving.image(at: Transition.duration / 2).size.width == 60)
    }

    @Test("several Spaces join at once")
    func severalJoin() throws {
        let transition = try #require(Transition(
            from: (icon(24), layout([(2, 24)])),
            to: (icon(96), layout([(1, 24), (2, 24), (3, 24), (4, 24)])),
            now: 0,
            systemSlides: false
        ))
        #expect(transition.image(at: 0).size.width == 24)
        #expect(transition.image(at: Transition.duration / 2).size.width == 60)
        #expect(transition.image(at: Transition.duration).size.width == 96)
    }

    @Test("an icon that changed width in another way is not animated")
    func unexplainedWidth() {
        #expect(Transition(
            from: (icon(90), layout([(1, 24), (2, 24)])), to: (icon(24), layout([(1, 24)])), now: 0
        ) == nil)
    }
}
