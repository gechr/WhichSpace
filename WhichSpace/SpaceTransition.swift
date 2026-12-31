import SwiftUI

/// Animates Spaces leaving or joining the menu bar icon. Each one shrinks away
/// or grows into place while the others close up or make room.
///
/// macOS 27 also slides an icon that changes width into place itself, a little
/// behind each new width. When Spaces leave, a gentle start and end keep the two
/// from pulling apart. When they join, the icon takes its full width at once and
/// opens up in step with that slide, or its end would pass under its neighbour.
struct SpaceTransition {
    static let duration = 0.35
    /// Whether macOS slides the icon
    static var systemSlides: Bool {
        if #available(macOS 27, *) {
            return true
        }
        return false
    }

    /// How long macOS goes on sliding an icon that has reached its new width
    private static let slideDelay = 0.2
    /// Fitted to how macOS 27.3 slides an icon, to within 1.5 points
    private static let slide = Spring(response: 0.54, dampingRatio: 0.75)

    /// A Space that is in only one of the two icons
    struct Gap: Equatable {
        /// Where it is in the icon that has it
        let source: Double
        let width: Double
        /// Where it would start in the icon that lacks it
        let position: Double
    }

    /// A strip of one of the icons
    private struct Piece {
        let icon: NSImage
        let start: Double
        let width: Double
        /// Whether it is a Space on its way in or out
        var isGap = false
    }

    /// The icon to end on
    let icon: NSImage
    let isOpening: Bool
    /// When the icon has stopped moving on screen
    let settles: TimeInterval
    private let followsSlide: Bool
    private let pieces: [Piece]
    private let started: TimeInterval

    init?(
        from old: (icon: NSImage, layout: StatusBarLayout),
        to new: (icon: NSImage, layout: StatusBarLayout),
        now: TimeInterval,
        systemSlides: Bool = Self.systemSlides
    ) {
        isOpening = new.layout.slots.count > old.layout.slots.count
        let (wide, narrow) = isOpening ? (new, old) : (old, new)
        let gaps = Self.gaps(from: wide.layout, to: narrow.layout)
        guard !gaps.isEmpty,
              abs(wide.icon.size.width - gaps.reduce(0) { $0 + $1.width } - narrow.icon.size.width) < 0.5
        else {
            return nil
        }
        // The Spaces that stay are drawn as they are in the new icon, as their
        // numbers can change
        var pieces: [Piece] = []
        var drawn = 0.0
        for gap in gaps {
            let end = isOpening ? gap.source : gap.position
            pieces.append(Piece(icon: new.icon, start: drawn, width: end - drawn))
            pieces.append(Piece(icon: wide.icon, start: gap.source, width: gap.width, isGap: true))
            drawn = isOpening ? gap.source + gap.width : gap.position
        }
        pieces.append(Piece(icon: new.icon, start: drawn, width: new.icon.size.width - drawn))
        followsSlide = isOpening && systemSlides
        self.pieces = pieces.filter { $0.width > 0 }
        icon = new.icon
        started = now
        settles = now + Self.duration + (systemSlides && !isOpening ? Self.slideDelay : 0)
    }

    /// The Spaces only the wide layout has, or none unless that is all that
    /// sets the two apart. The separators between displays stay where they are.
    static func gaps(from wide: StatusBarLayout, to narrow: StatusBarLayout) -> [Gap] {
        let kept = Dictionary(narrow.slots.map { ($0.spaceID, $0) }) { first, _ in first }
        guard !kept.isEmpty, narrow.slots.count < wide.slots.count,
              wide.slots.map(\.spaceID).filter({ kept[$0] != nil }) == narrow.slots.map(\.spaceID)
        else {
            return []
        }
        var gaps: [Gap] = []
        var removed = 0.0
        for slot in wide.slots {
            guard let same = kept[slot.spaceID] else {
                gaps.append(Gap(source: slot.startX, width: slot.width, position: slot.startX - removed))
                removed += slot.width
                continue
            }
            guard abs(slot.startX - removed - same.startX) < 0.5, abs(slot.width - same.width) < 0.5 else {
                return []
            }
        }
        return gaps
    }

    func isFinished(at now: TimeInterval) -> Bool {
        now >= started + Self.duration
    }

    func image(at now: TimeInterval) -> NSImage {
        let time = min(1, max(0, (now - started) / Self.duration))
        let eased = followsSlide
            ? min(1, Self.slide.value(target: 1.0, time: time * Self.duration))
            : time * time * (3 - 2 * time)
        // How much of each gap shows. Whole points in all, as macOS keeps what it
        // draws at a fraction of a point and reuses it for the icon at rest.
        let gaps = pieces.reduce(0) { $0 + ($1.isGap ? $1.width : 0) }
        let part = (gaps * (isOpening ? eased : 1 - eased)).rounded() / gaps
        let width = followsSlide
            ? icon.size.width
            : pieces.reduce(0) { $0 + $1.width * ($1.isGap ? part : 1) }
        let image = NSImage(size: NSSize(width: width, height: icon.size.height), flipped: false) { [pieces] bounds in
            var x = 0.0
            for piece in pieces {
                let scale = piece.isGap ? part : 1
                let target = NSRect(x: x, y: 0, width: piece.width * scale, height: bounds.height)
                piece.icon.draw(
                    // Scaled evenly, so that it does not look squeezed
                    in: target.insetBy(dx: 0, dy: bounds.height * (1 - scale) / 2),
                    from: NSRect(x: piece.start, y: 0, width: piece.width, height: bounds.height),
                    operation: .sourceOver,
                    fraction: scale
                )
                x += target.width
            }
            return true
        }
        image.isTemplate = pieces.allSatisfy(\.icon.isTemplate)
        return image
    }
}
