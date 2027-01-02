import AppKit
import os.log

/// Draws each Space's label over its title in Mission Control.
///
/// Only Apple's own processes can set the titles, so this draws over
/// them in a click-through panel instead.
@MainActor
final class MissionControlLabels {
    /// One Space in the Spaces bar.
    struct Cell: Equatable {
        /// The native title, e.g. "Desktop 1"
        let title: String
        /// Top-left screen coordinates, except that macOS 27 reports the
        /// centre of the cell as its origin
        let frame: CGRect
    }

    /// A display's Spaces bar as Mission Control lays it out.
    struct Bar: Equatable {
        let displayID: CGDirectDisplayID?
        let cells: [Cell]
        /// Whether the frames are where the cells are now, rather than where
        /// Accessibility says they are heading
        var isLive = false
        /// The strip along the top of the screen that slides in with the titles
        var height = 0.0
    }

    /// A Space's menu bar icon at a size to draw it, compared by identity.
    struct Artwork: Equatable {
        let image: CGImage
        let size: CGSize

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.image === rhs.image
        }
    }

    /// How a Space looks in the menu bar.
    struct Look {
        /// Opaque, so it always hides the native title
        let background: NSColor
        /// The line around the label for an outline style
        var outline: NSColor?
        /// The icon, its label shortened to fit the width when it can be
        let artwork: (_ width: Double) -> Artwork?
    }

    /// A label to draw, framed in top-left screen coordinates.
    struct Badge: Equatable {
        let spaceID: Int
        let background: NSColor
        let outline: NSColor?
        let artwork: Artwork
        let frame: CGRect
        /// The size of the icon and corners, which shrink with their cell
        let scale: Double
        /// The opaque backing behind a gap that the native highlight reaches
        /// across, when the label has no room to cover it.
        let highlightCover: CGRect?
    }

    private nonisolated static let logger = Logger(
        subsystem: "io.gechr.WhichSpace", category: "MissionControlLabels"
    )
    /// WindowServer event that fires as Mission Control opens and closes,
    /// established empirically on macOS 27. It is occasionally missed.
    private nonisolated static let missionControlEvent: UInt32 = 1508
    /// Fires as windows join a Space, which Mission Control's own always do,
    /// but so does every other new window
    private nonisolated static let windowAddedEvent: UInt32 = 1325
    /// Gathers a burst of window events into one look
    private static let lookDelay = Duration.milliseconds(50)
    /// Short enough to move the labels on every frame
    private static let trackingInterval = Duration.milliseconds(8)
    /// How often to ask Accessibility which cells there are, which is slower
    private static let barInterval = Duration.milliseconds(33)
    /// The window layer of the previews while the bar is expanded
    private nonisolated static let previewLayer = 15
    /// The window layer of the bar itself
    private nonisolated static let barLayer = 14

    /// Whether WindowManager uses this layer only for Mission Control.
    nonisolated static func isMissionControlLayer(_ layer: Int?) -> Bool {
        layer == previewLayer || layer == barLayer
    }

    /// How long to keep looking for a Spaces bar that is not there
    private static let idleTimeout = Duration.seconds(1)
    /// How long after an event the bar can come or go, so that it is looked for
    /// on every frame
    private static let changeInterval = Duration.milliseconds(100)
    /// How often to look for a bar that is yet to appear
    private static let lookInterval = Duration.milliseconds(16)
    /// How far above the screen the bar's lower edge starts
    private nonisolated static let slideMargin = 4.0
    /// Frames are in whole points, so a bar in place can seem to be this far off
    private nonisolated static let slideTolerance = 1.0
    /// The native title's strip while the bar shows only titles, where the
    /// current Space's is highlighted
    private nonisolated static let collapsedTitleHeight = 24.0
    /// How far a label reaches past the native highlight, so that its smoothed
    /// corners lie outside those underneath. The highlight can sit half a
    /// point off centre and be a point wider than measured, so the sides need
    /// more.
    private nonisolated static let highlightMargin = CGSize(width: 2, height: 0.5)
    /// How far a label reaches past the highlight when its neighbours have to
    /// make room for it
    private nonisolated static let crowdedHighlightMargin = 1.0
    /// How much narrower a label can be without a highlight to hide
    private nonisolated static let plainInset = 4.0
    /// The strip between a full-size preview's outline and its cell's bottom
    private nonisolated static let expandedTitleHeight = 18.0
    private nonisolated static let expandedTitleInset = 19.5
    /// A cell's height when the bar has room. Mission Control scales a cell as
    /// a whole when many share the bar, and enlarges those near the pointer.
    private nonisolated static let fullCellHeight = 129.0
    /// Keeps the text on a shrunken label readable
    private nonisolated static let minimumScale = 0.7
    private nonisolated static let titleSpacing = 2.0
    /// How long to hold the labels still while cells and previews disagree,
    /// as they do for a moment when a Space is added or removed
    private static let settleTimeout = Duration.milliseconds(250)

    /// Set once from `start()` before registration, then only used on the
    /// main queue
    private nonisolated(unsafe) weak static var active: MissionControlLabels?

    private let appState: AppState
    private var tracking: Task<Void, Never>?
    private var lastEvent = ContinuousClock.now
    private var pendingLook: Task<Void, Never>?
    private var panels: [CGDirectDisplayID: MissionControlLabelsPanel] = [:]
    /// Icons drawn since Mission Control opened, by Space and label length.
    /// The labels move on every frame, but their icons rarely change.
    private var artworks: [Int: [Int: Artwork]] = [:]
    private var artworkDisplays: [DisplaySpaceInfo] = []
    private var artworkRevision = 0
    private var artworkDarkMode = false
    private var drawnBars: [CGDirectDisplayID: Bar] = [:]
    private var wasPressed = false
    private var trackedPreviews: [CGWindowID: TrackedPreview] = [:]

    init(appState: AppState) {
        self.appState = appState
    }

    /// Before macOS 27 the previews have no windows, which leaves nothing to
    /// follow while they move.
    nonisolated static let minimumMacOS = 27

    nonisolated static var isSupported: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= minimumMacOS
    }

    /// Listens for Mission Control. The setting is read on each event, so
    /// turning it on or off takes effect the next time it opens.
    func start() {
        guard Self.isSupported else {
            return
        }
        Self.active = self
        for event in [Self.missionControlEvent, Self.windowAddedEvent] {
            let result = SLSRegisterConnectionNotifyProc(_CGSDefaultConnection(), Self.notifyProc, event, nil)
            if result != .success {
                Self.logger.error("Cannot register for WindowServer event \(event): \(result.rawValue)")
            }
        }
    }

    /// WindowServer calls this on whichever thread receives the event.
    private nonisolated static let notifyProc: CGSConnectionNotifyProc = { event, _, _, _, _ in
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if event == missionControlEvent {
                    active?.lastEvent = .now
                    active?.startTracking()
                } else {
                    active?.lookSoon()
                }
            }
        }
    }

    // MARK: - Tracking

    /// Starts tracking if Mission Control turns out to be open. A single look,
    /// because most new windows have nothing to do with it.
    private func lookSoon() {
        guard appState.store.showLabelsInMissionControl, tracking == nil, pendingLook == nil else {
            return
        }
        pendingLook = Task { [weak self] in
            try? await Task.sleep(for: Self.lookDelay)
            guard let self else {
                return
            }
            pendingLook = nil
            if appState.store.showLabelsInMissionControl, tracking == nil, !MissionControlSpacesBar.bars().isEmpty {
                startTracking()
            }
        }
    }

    /// Follows the Spaces bar until it closes or never appears. The event only
    /// says when to look, so a stray one draws nothing and a missed close
    /// cannot strand a badge.
    private func startTracking() {
        guard appState.store.showLabelsInMissionControl, tracking == nil else {
            return
        }
        tracking = Task { [weak self] in
            await self?.track()
            self?.hide()
            self?.tracking = nil
        }
    }

    private func track() async {
        let clock = ContinuousClock()
        let owner = MissionControlSpacesBar.windowManagerPID
        var lastSeen = clock.now
        var lastRead: ContinuousClock.Instant?
        var bars: [Bar] = []
        var slide = MissionControlSlide(start: clock.now)
        var normalFrames: [CGWindowID: CGRect?] = [:]
        var unsettledSince: ContinuousClock.Instant?
        while !Task.isCancelled, clock.now - lastSeen < Self.idleTimeout, appState.store.showLabelsInMissionControl {
            let isChanging = bars.isEmpty || clock.now - lastEvent < Self.changeInterval
            if isChanging || lastRead.map({ clock.now - $0 >= Self.barInterval }) ?? true {
                let read = MissionControlSpacesBar.bars(previous: bars)
                lastRead = clock.now
                guard !read.isEmpty || !bars.isEmpty else {
                    try? await Task.sleep(for: Self.lookInterval)
                    continue
                }
                if bars.isEmpty {
                    slide = MissionControlSlide(start: clock.now)
                }
                // Accessibility loses the bar as soon as it starts to leave,
                // even under a swipe, and gets it back if the swipe is undone
                slide.turn(closing: read.isEmpty, at: clock.now)
                if !read.isEmpty {
                    bars = read
                    lastSeen = clock.now
                    updateSpacesIfStale(bars, pressed: NSEvent.pressedMouseButtons & 1 != 0)
                }
            }
            let screen = screen(ownedBy: owner, normalFrames: &normalFrames)
            slide.update(with: screen.windows, at: clock.now, destinations: MissionControlSpacesBar.windowFrames)
            if slide.isClosing {
                let hasPreviews = drawnBars.values.contains { Self.departure(of: $0, previews: screen.previews) != nil }
                guard screen.hasBar, hasPreviews || slide.progress > 0.01 else {
                    return
                }
                // A swipe can hold the bar part of the way for any time
                if hasPreviews || slide.isHeld {
                    lastSeen = clock.now
                }
                // macOS may stop drawing the panel now, so it leaves as it is
                for (displayID, bar) in drawnBars {
                    let shift = Self.departure(of: bar, previews: screen.previews) ?? Self.shift(of: bar, in: slide)
                    if let panel = panels[displayID], !Self.isReset(shift, isClear: panel.isClear) {
                        panel.move(by: shift)
                    }
                }
                try? await Task.sleep(for: Self.trackingInterval)
                continue
            }
            let placements = bars.map { bar in
                Self.live(bar, previews: screen.previews).map { Self.place($0, for: bar, in: slide) }
            }
            // The Spaces are known a few frames before the bar shows them
            let hasEverySpace = drawnBars.isEmpty || matchesSpaces(bars)
            if hasEverySpace, !placements.contains(where: { $0 == nil }) {
                unsettledSince = nil
                draw(placements.compactMap(\.self))
            } else if let since = unsettledSince, clock.now - since > Self.settleTimeout {
                // They never agreed, so trust Accessibility
                draw(zip(placements, bars).map { $0 ?? Self.place($1, for: $1, in: slide) })
            } else {
                unsettledSince = unsettledSince ?? clock.now
            }
            try? await Task.sleep(for: Self.trackingInterval)
        }
    }

    /// Whether each bar has a cell for every Space on its display.
    func matchesSpaces(_ bars: [Bar]) -> Bool {
        let displays = appState.allDisplaysSpaceInfo
        return displays.allSatisfy { display in
            let bar = SpaceCloser.displayGroup(
                for: MissionControlSpacesBar.cgDisplayID(for: display.displayID),
                in: bars,
                displayCount: displays.count,
                groupDisplayID: \.displayID
            )
            return bar.map { $0.cells.count == display.entries.count } ?? true
        }
    }

    /// A drop can change the order without changing the count. Read again
    /// after release, using the usual trailing read for a late change.
    func updateSpacesIfStale(_ bars: [Bar], pressed: Bool) {
        let released = wasPressed && !pressed
        wasPressed = pressed
        let shown = bars.reduce(0) { $0 + $1.cells.count }
        let known = appState.allDisplaysSpaceInfo.reduce(0) { $0 + $1.entries.count }
        if shown > 0, shown != known {
            appState.forceSpaceUpdate()
        } else if released {
            appState.handleSpaceUpdate(.fallback)
        }
    }

    /// Where a preview was last seen, and when its listed frame last changed.
    private struct TrackedPreview {
        let listed: CGRect
        let exact: CGRect
        let changed: ContinuousClock.Instant
    }

    /// What WindowServer shows right now.
    private struct Screen {
        /// The previews, each a window of its own while the bar is expanded
        var previews: [CGRect] = []
        var windows: [MissionControlSlide.Window] = []
        var hasBar = false
    }

    /// One look at the windows, which follows Mission Control's animation. The
    /// frames they return to are asked for once and kept in `normalFrames`.
    private func screen(ownedBy owner: pid_t?, normalFrames: inout [CGWindowID: CGRect?]) -> Screen {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        var screen = Screen()
        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  layer == 0 || layer == Self.previewLayer || layer == Self.barLayer
            else {
                continue
            }
            let isMissionControl = window[kCGWindowOwnerPID as String] as? pid_t == owner
            if layer == Self.barLayer {
                screen.hasBar = screen.hasBar || isMissionControl
                continue
            }
            guard layer == Self.previewLayer || !isMissionControl,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  let id = window[kCGWindowNumber as String] as? CGWindowID
            else {
                continue
            }
            if layer == Self.previewLayer {
                screen.previews.append(exactFrame(of: id, listed: frame))
            } else {
                let normal = normalFrames[id] ?? Self.normalFrame(of: id)
                normalFrames[id] = .some(normal)
                if let normal {
                    screen.windows.append(MissionControlSlide.Window(id: id, normal: normal, current: frame))
                }
            }
        }
        return screen
    }

    /// Where a preview is drawn. Its listed frame is rounded out to whole
    /// points, which shakes a label that follows it. The exact one takes two
    /// calls, so it is read only until the preview stops moving.
    private func exactFrame(of window: CGWindowID, listed: CGRect) -> CGRect {
        let now = ContinuousClock.now
        let last = trackedPreviews[window]
        let isSame = last?.listed == listed
        if let last, isSame, now - last.changed > Self.settleTimeout {
            return last.exact
        }
        var transform = CGAffineTransform.identity
        var exact = listed
        if let size = Self.normalFrame(of: window)?.size,
           SLSGetCatenatedWindowTransform(_CGSDefaultConnection(), window, &transform) == .success
        {
            // It leads from the screen to the window
            let frame = CGRect(origin: .zero, size: size).applying(transform.inverted())
            exact = listed.insetBy(dx: -1, dy: -1).contains(frame) ? frame : listed
        }
        let changed = isSame ? last?.changed ?? now : now
        trackedPreviews[window] = TrackedPreview(listed: listed, exact: exact, changed: changed)
        return exact
    }

    private static func normalFrame(of window: CGWindowID) -> CGRect? {
        var frame = CGRect.zero
        return SLSGetWindowBounds(_CGSDefaultConnection(), window, &frame) == .success ? frame : nil
    }

    private func hide() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels = [:]
        artworks = [:]
        artworkDisplays = []
        drawnBars = [:]
        trackedPreviews = [:]
        wasPressed = false
    }

    // MARK: - Drawing

    /// Where a bar's labels are drawn, and how far the panel is moved from there.
    ///
    /// While Mission Control animates, macOS can stop showing what the panel
    /// draws, so labels that slide are drawn once and the panel is moved.
    struct Placement: Equatable {
        let bar: Bar
        let shift: CGVector
    }

    /// Places a bar whose previews slide up or down where they will end up, and
    /// any other where its previews are, such as one they are dragged in.
    nonisolated static func place(_ live: Bar, for bar: Bar, in slide: MissionControlSlide) -> Placement {
        guard live.isLive else {
            return Placement(bar: live, shift: shift(of: live, in: slide))
        }
        let shifts = zip(bar.cells, live.cells).map {
            CGVector(dx: $1.frame.minX - $0.frame.minX, dy: $1.frame.minY - $0.frame.minY)
        }
        guard let first = shifts.first, abs(first.dy) > slideTolerance,
              shifts.allSatisfy({ abs($0.dy - first.dy) <= slideTolerance * 2 })
        else {
            return Placement(bar: live, shift: .zero)
        }
        // They spread out from the pointer as the bar expands around it
        let isLevel = shifts.allSatisfy { abs($0.dx - first.dx) <= slideTolerance * 2 }
        return Placement(
            bar: Bar(displayID: bar.displayID, cells: bar.cells, isLive: true, height: bar.height),
            shift: CGVector(dx: isLevel ? first.dx : 0, dy: first.dy)
        )
    }

    /// How far the bar itself has to go.
    nonisolated static func shift(of bar: Bar, in slide: MissionControlSlide) -> CGVector {
        CGVector(dx: 0, dy: (slide.progress - 1) * (bar.height + slideMargin))
    }

    /// How far a bar's previews are from where they were drawn as they leave,
    /// or nil without any. The one that opens to fill the screen changes size
    /// and can cross the others, so each is matched by size and place.
    nonisolated static func departure(of bar: Bar, previews: [CGRect]) -> CGVector? {
        // Further than this is another display's bar
        let limit = (bar.height + slideMargin) * 2
        var highest: CGVector?
        for cell in bar.cells.map(\.frame) {
            var nearest: CGVector?
            for preview in previews where abs(preview.width - cell.width) <= 3 {
                let shift = CGVector(dx: preview.midX - cell.minX, dy: preview.midY - cell.minY)
                let isNear = abs(shift.dx) < min(cell.width / 2, abs(nearest?.dx ?? .infinity))
                if isNear, shift.dy <= slideTolerance, shift.dy > -limit {
                    nearest = shift
                }
            }
            if let nearest, nearest.dy < highest?.dy ?? .infinity {
                highest = nearest
            }
        }
        guard let highest else {
            return nil
        }
        return abs(highest.dy) <= slideTolerance ? .zero : highest
    }

    /// Whether the previews have jumped back into place after leaving. macOS
    /// puts them there for a moment before it removes them, and following
    /// would show the labels again.
    nonisolated static func isReset(_ shift: CGVector, isClear: Bool) -> Bool {
        isClear && shift == .zero
    }

    /// Whether a shift takes every label past the top of its display.
    nonisolated static func isOutOfView(_ frames: [CGRect], shift: CGVector, display: CGRect) -> Bool {
        shift.dy < 0 && frames.allSatisfy { $0.maxY + shift.dy <= display.minY }
    }

    private func draw(_ placements: [Placement]) {
        let displays = appState.allDisplaysSpaceInfo
        let isRestyled = artworkRevision != appState.store.mutationCount ||
            artworkDarkMode != appState.menuBarDarkModeEnabled || artworkDisplays != displays
        if isRestyled {
            artworks = [:]
            artworkDisplays = displays
            artworkRevision = appState.store.mutationCount
            artworkDarkMode = appState.menuBarDarkModeEnabled
        }
        var remaining = Set(panels.keys)
        for display in displays {
            guard let displayID = MissionControlSpacesBar.cgDisplayID(for: display.displayID) else {
                continue
            }
            remaining.remove(displayID)
            let placement = SpaceCloser.displayGroup(
                for: displayID,
                in: placements,
                displayCount: displays.count,
                groupDisplayID: \.bar.displayID
            )
            let bar = placement?.bar
            let shift = placement?.shift ?? .zero
            panels[displayID]?.move(by: shift)
            // Comparing takes about a microsecond, and planning the labels
            // hundreds. Most frames find the bar where it was.
            if !isRestyled, let bar, panels[displayID] != nil, drawnBars[displayID] == bar {
                continue
            }
            let badges = bar.map {
                Self.badges(
                    bar: $0, entries: display.entries, activeSpaceID: display.activeSpaceID, look: look(ofSpace:)
                )
            } ?? []
            if let panel = panels[displayID] {
                panel.show(badges, slides: bar.map { Self.slides(from: drawnBars[displayID], to: $0) } ?? false)
            } else if !badges.isEmpty {
                let panel = MissionControlLabelsPanel(displayBounds: CGDisplayBounds(displayID))
                panels[displayID] = panel
                panel.show(badges, slides: false)
                panel.move(by: shift)
                panel.present()
            }
            drawnBars[displayID] = bar
        }
        for id in remaining {
            panels.removeValue(forKey: id)?.orderOut(nil)
            drawnBars[id] = nil
        }
    }

    /// The Space's menu bar icon, which is its number when it has no label,
    /// symbol or emoji. Nil for a full-screen Space.
    func look(ofSpace spaceID: Int) -> Look? {
        guard let target = appState.spaceTarget(forSpaceID: spaceID), Int(target.defaultLabel) != nil else {
            return nil
        }
        let store = appState.store
        let (space, display) = (target.position, target.displayID)
        let label = SpacePreferences.label(forSpace: space, display: display, store: store)
        let symbol = SpacePreferences.symbol(forSpace: space, display: display, store: store)
        let isSymbolOnly = label == nil && symbol != nil
        let darkMode = appState.menuBarDarkModeEnabled
        let style: IconStyle = if label != nil {
            SpacePreferences.labelStyle(forSpace: space, display: display, store: store) ?? .fallback
        } else if let symbol {
            symbol.containsEmoji ? .fallback : .transparent
        } else {
            SpacePreferences.iconStyle(forSpace: space, display: display, store: store) ?? .fallback
        }
        let custom = SpacePreferences.colors(forSpace: space, display: display, store: store).map {
            Self.opaque($0, style: style, darkMode: darkMode)
        }
        let shade = Self.shade(custom: isSymbolOnly ? nil : custom, style: style, darkMode: darkMode)
        var overrides = IconPreviewOverrides()
        overrides.colors = custom
        if !isSymbolOnly {
            overrides.symbolWrap = .inside
            if shade.outline != nil {
                overrides.labelStyle = .transparent
            }
        }
        let length = label?.count ?? .max
        return Look(background: shade.background, outline: shade.outline) { [weak self] width in
            var limit = length
            while true {
                let artwork = self?.artwork(
                    spaceID, space: space, display: display, limit: limit, darkMode: darkMode, overrides: overrides
                )
                guard let artwork else {
                    return nil
                }
                if artwork.size.width <= width || label == nil || limit <= 1 {
                    return artwork
                }
                limit -= 1
            }
        }
    }

    private func artwork(
        _ spaceID: Int,
        space: Int,
        display: String,
        limit: Int,
        darkMode: Bool,
        overrides: IconPreviewOverrides
    ) -> Artwork? {
        if let drawn = artworks[spaceID]?[limit] {
            return drawn
        }
        let icon = appState.renderer.settingsIcon(
            forSpace: space, display: display, darkMode: darkMode, labelLimit: limit, overrides: overrides
        )
        guard let artwork = Artwork(icon) else {
            return nil
        }
        artworks[spaceID, default: [:]][limit] = artwork
        return artwork
    }

    // MARK: - Colors

    /// Drops every colour's transparency, which would let the native title
    /// show through. A colour that is fully clear has none to keep.
    nonisolated static func opaque(_ colors: SpaceColors, style: IconStyle, darkMode: Bool) -> SpaceColors {
        func solid(_ color: NSColor) -> NSColor? {
            color.alphaComponent > 0 ? color.withAlphaComponent(1) : nil
        }
        let filled = IconColors.filledColors(darkMode: darkMode)
        let background = solid(colors.background) ?? filled.background
        // A knockout glyph can't expose the native title. Contrast its
        // replacement with the actual pill, including outline styles.
        let base = SpaceColors(foreground: .clear, background: background)
        let pill = shade(custom: base, style: style, darkMode: darkMode).background
        let light = (pill.usingColorSpace(.genericGray)?.whiteComponent ?? 1) > 0.5
        return SpaceColors(
            foreground: solid(colors.foreground) ?? (light ? .black : .white),
            background: background,
            symbol: colors.symbol.flatMap(solid),
            symbolBackground: colors.symbolBackground.flatMap(solid)
        )
    }

    /// What a label is painted with. The background is always opaque.
    struct Shade {
        let background: NSColor
        var outline: NSColor?
    }

    /// Gives the whole label the style its icon has in the menu bar: a filled
    /// shape fills it, and an outline runs around it.
    nonisolated static func shade(custom: SpaceColors?, style: IconStyle, darkMode: Bool) -> Shade {
        let plain = NSColor(
            srgbRed: darkMode ? 0.2 : 0.93,
            green: darkMode ? 0.2 : 0.93,
            blue: darkMode ? 0.2 : 0.93,
            alpha: 1
        )
        switch style {
        case .circle, .hexagon, .pentagon, .pill, .slim, .square, .triangle:
            let color = custom?.background ?? IconColors.filledColors(darkMode: darkMode).background
            return Shade(background: color)
        case .circleOutline, .hexagonOutline, .pentagonOutline, .pillOutline, .slimOutline, .squareOutline,
             .triangleOutline:
            let line = custom?.background ?? IconColors.outlineColors(darkMode: darkMode).background
            return Shade(background: plain, outline: line)
        case .stroke, .transparent:
            return Shade(background: plain)
        }
    }

    // MARK: - Planning

    /// Replaces a bar's frames with those of its previews, or returns nil
    /// while there are previews but not one in place for each cell.
    ///
    /// The windows carry no identity. Those of a bar share the proportions of
    /// its cells at any size, and left to right gives their order.
    nonisolated static func live(_ bar: Bar, previews: [CGRect]) -> Bar? {
        guard let size = bar.cells.first?.frame.size, size.height > 0 else {
            return bar
        }
        let proportions = size.width / size.height
        let display = bar.displayID.map(CGDisplayBounds)
        let own = previews
            .filter { $0.height > 0 && abs($0.width / $0.height / proportions - 1) < 0.05 }
            .filter { preview in display.map { $0.intersects(preview) } ?? true }
            .sorted { $0.midX < $1.midX }
        guard !own.isEmpty else {
            return bar
        }
        guard own.count == bar.cells.count, !isStacked(own, in: bar) else {
            return nil
        }
        let cells = zip(bar.cells, own).map { cell, preview in
            Cell(
                title: cell.title,
                frame: CGRect(x: preview.midX, y: preview.midY, width: preview.width, height: preview.height)
            )
        }
        return Bar(displayID: bar.displayID, cells: cells, isLive: true, height: bar.height)
    }

    /// Previews start out in the corner of the screen, on top of each other.
    private nonisolated static func isStacked(_ previews: [CGRect], in bar: Bar) -> Bool {
        guard let first = bar.cells.first?.frame, let last = bar.cells.last?.frame,
              let left = previews.first, let right = previews.last
        else {
            return false
        }
        return previews.count == 1
            ? abs(left.midX - first.minX) > first.width * 2
            : right.midX - left.midX < (last.minX - first.minX) / 4
    }

    /// Whether the row slid between two readings, for a bar that reports only
    /// where its cells end up. Cells that change size are following the
    /// pointer, which happens at once.
    nonisolated static func slides(from old: Bar?, to new: Bar) -> Bool {
        guard let old, !new.isLive, old != new else {
            return false
        }
        guard old.cells.count == new.cells.count else {
            return true
        }
        return zip(old.cells, new.cells).allSatisfy { abs($0.frame.width - $1.frame.width) < 0.5 }
    }

    /// Pairs each Desktop with its cell. A bar whose count differs
    /// from the snapshot is skipped, because its positions could name the
    /// wrong Space.
    ///
    /// While the bar is collapsed, the native highlight behind the active
    /// Space's title keeps its full width however crowded the bar gets.
    static func badges(
        bar: Bar,
        entries: [SpaceEntry],
        activeSpaceID: Int? = nil,
        look: (Int) -> Look?
    ) -> [Badge] {
        guard bar.cells.count == entries.count else {
            return []
        }
        let collapsed = isCollapsed(bar)
        var slots = titleSlots(in: bar)
        var highlightCover: CGRect?
        if collapsed, bar.cells.count > 1,
           let active = entries.firstIndex(where: { $0.id == activeSpaceID && $0.regularIndex != nil })
        {
            highlightCover = coverHighlight(ofCell: active, in: bar, slots: &slots)
        }
        return zip(entries, zip(bar.cells, slots)).compactMap { entry, pair in
            let (cell, slot) = pair
            guard entry.regularIndex != nil,
                  let look = look(entry.id),
                  let artwork = look.artwork(slot.frame.width / slot.scale)
            else {
                return nil
            }
            // Never narrower than the native title, which would show
            // either side of a short label
            let isHighlighted = collapsed && entry.id == activeSpaceID
            let width: Double
            if !collapsed || bar.cells.count == 1 {
                let room = MissionControlLabelsPanel.width(of: withTwoDigits(cell.title))
                let native = room + (isHighlighted ? highlightMargin.width : -plainInset) * 2
                width = min(slot.scale * max(artwork.size.width, native), slot.frame.width)
            } else {
                width = slot.frame.width
            }
            return Badge(
                spaceID: entry.id,
                background: look.background,
                outline: look.outline,
                artwork: artwork,
                frame: CGRect(
                    x: slot.frame.midX - width / 2,
                    y: slot.frame.minY,
                    width: width,
                    height: slot.frame.height
                ),
                scale: slot.scale,
                highlightCover: isHighlighted ? highlightCover : nil
            )
        }
    }

    /// Widens the current Space's slot over the native highlight, and narrows
    /// those beside it to keep the gaps even. A neighbour whose own title would
    /// show keeps its slot, and the backing returned here fills that gap.
    private static func coverHighlight(
        ofCell index: Int,
        in bar: Bar,
        slots: inout [(frame: CGRect, scale: Double)]
    ) -> CGRect? {
        let cells = bar.cells
        let centre: Double = cells[index].frame.minX
        let reach: Double = MissionControlLabelsPanel.width(of: cells[index].title) / 2 + crowdedHighlightMargin
        let slot = slots[index].frame
        // To the pixel on a Retina display, like the slots
        var left: Double = min(((centre - reach) * 2).rounded(.down) / 2, slot.minX)
        var right: Double = max(((centre + reach) * 2).rounded(.up) / 2, slot.maxX)
        var cover: (left: Double, right: Double) = (slot.midX, slot.midX)
        if index > 0, left < slot.minX {
            let neighbour = slots[index - 1].frame
            let edge: Double = left - titleSpacing
            let titleEnd: Double = cells[index - 1].frame.minX + titleReach(of: cells[index - 1])
            if edge >= titleEnd {
                slots[index - 1].frame.size.width = edge - neighbour.minX
            } else {
                cover.left = left
                left = slot.minX
            }
        }
        if index < cells.count - 1, right > slot.maxX {
            let neighbour = slots[index + 1].frame
            let edge: Double = right + titleSpacing
            let titleStart: Double = cells[index + 1].frame.minX - titleReach(of: cells[index + 1])
            if edge <= titleStart {
                slots[index + 1].frame = CGRect(
                    x: edge, y: neighbour.minY, width: neighbour.maxX - edge, height: neighbour.height
                )
            } else {
                cover.right = right
                right = slot.maxX
            }
        }
        slots[index].frame = CGRect(x: left, y: slot.minY, width: right - left, height: slot.height)
        guard cover.left < cover.right else {
            return nil
        }
        return CGRect(x: cover.left, y: slot.minY, width: cover.right - cover.left, height: slot.height)
    }

    /// How far a native title's text reaches either side of its centre. One
    /// that Accessibility could not read may reach any distance.
    private static func titleReach(of cell: Cell) -> Double {
        cell.title.isEmpty
            ? .infinity
            : MissionControlLabelsPanel.width(of: cell.title) / 2 - MissionControlLabelsPanel.padding
    }

    /// The title with a two-digit number, which gives every label the same
    /// width. A lone Desktop has no number until another joins it.
    private nonisolated static func withTwoDigits(_ title: String) -> String {
        let digits = title.reversed().prefix(while: \.isNumber).count
        guard digits < 2 else {
            return title
        }
        return digits == 0 ? title + " 10" : title.dropLast() + "10"
    }

    /// Whether the bar shows only titles, as it does until the pointer reaches
    /// it. Its cells keep their full size, so they overlap.
    private nonisolated static func isCollapsed(_ bar: Bar) -> Bool {
        // Previews have windows from the moment they start to appear
        guard !bar.isLive else {
            return false
        }
        // A lone Desktop has no neighbour to overlap
        guard bar.cells.count > 1 else {
            return true
        }
        // Kept in steps, as Xcode 26 cannot type-check this as one expression
        return zip(bar.cells, bar.cells.dropFirst()).contains { left, right in
            let distance = right.frame.minX - left.frame.minX
            let averageWidth = (left.frame.width + right.frame.width) / 2
            return distance < averageWidth - titleSpacing * 2
        }
    }

    /// The room each label has, and the scale to draw it at. Under a preview
    /// both follow the preview. While the bar is collapsed, each label reaches
    /// halfway to its neighbours instead. macOS spaces the titles by a point or
    /// two more or less, which shows in the widths rather than the gaps.
    nonisolated static func titleSlots(in bar: Bar) -> [(frame: CGRect, scale: Double)] {
        let cells = bar.cells.map(\.frame)
        let collapsed = isCollapsed(bar)
        let pitches = zip(cells, cells.dropFirst()).map { $1.minX - $0.minX }
        return cells.enumerated().map { index, cell in
            let bottom = cell.minY + cell.height / 2
            guard !collapsed else {
                func edge(after index: Int) -> Double {
                    // To the pixel on a Retina display, or the gaps would blur
                    ((cells[index].minX + pitches[index] / 2) * 2).rounded() / 2
                }
                // An outer label reaches as far on its free side as on the other
                let first = index > 0 ? edge(after: index - 1) : nil
                let last = index < pitches.count ? edge(after: index) : nil
                let left = max(first ?? last.map { cell.minX * 2 - $0 } ?? -.infinity, cell.minX - cell.width / 2)
                let right = min(last ?? first.map { cell.minX * 2 - $0 } ?? .infinity, cell.minX + cell.width / 2)
                let width = right - left - titleSpacing
                let frame = CGRect(
                    x: left + titleSpacing / 2,
                    y: bottom - collapsedTitleHeight - highlightMargin.height,
                    width: width,
                    height: collapsedTitleHeight + highlightMargin.height * 2
                )
                return (frame, 1)
            }
            let cellScale = cell.height / fullCellHeight
            let scale = min(max(cellScale, minimumScale), 1)
            let width = cell.width - titleSpacing
            // A partly magnified preview shows full-size text before it reaches full height.
            let inset = min(expandedTitleInset, 22 * cellScale)
            let frame = CGRect(
                x: cell.minX - width / 2,
                y: bottom - inset,
                width: width,
                height: expandedTitleHeight * scale
            )
            return (frame, scale)
        }
    }
}

// MARK: - Slide

/// How far Mission Control's bar has slid into view.
///
/// The bar slides inside its own window, which reports nothing about it. The
/// user's windows shrink into place in step with it, at any speed and under a
/// trackpad swipe, so this follows one of them. With none to follow, as on an
/// empty Desktop, the bar is taken to move at its usual pace.
struct MissionControlSlide {
    struct Window: Equatable {
        let id: CGWindowID
        /// Where the window is outside Mission Control
        let normal: CGRect
        var current: CGRect
    }

    /// A shorter trip says too little, as frames are in whole points
    private static let minimumTravel = 60.0
    /// How far rounding can put a window off its path
    private static let tolerance = 2.0
    /// Fitted to the bar's movement as recorded on macOS 27.3
    private static let springRate = 28.0
    /// How long the window can take to leave, as it does under a slow swipe
    private static let patience = Duration.milliseconds(100)

    private(set) var isClosing = false
    /// From 0 while the bar is out of view to 1 once it is in place
    private(set) var progress = 0.0
    /// Whether a window shows the bar to be part of the way, which can last as
    /// long as a swipe is held
    var isHeld: Bool {
        (measured ?? 0) > 0
    }

    private var start: ContinuousClock.Instant
    private var remaining = 1.0
    private var measured: Double?
    /// The window to follow, with its frame in Mission Control as `current`
    private var followed: Window?
    private var windows: [Window] = []
    private var destinations: [CGRect] = []

    init(start: ContinuousClock.Instant) {
        self.start = start
    }

    /// Carries on from where the bar is if it changes direction, as it can
    /// under a swipe.
    mutating func turn(closing: Bool, at time: ContinuousClock.Instant) {
        guard closing != isClosing else {
            return
        }
        isClosing = closing
        start = time
        remaining = 1
        if closing, progress == 1 {
            followed = windows
                .filter { Self.travel($0) >= Self.minimumTravel }
                .max { Self.travel($0) < Self.travel($1) }
            // On an empty Desktop, Accessibility drops the bar about one
            // frame before it starts moving.
            if followed == nil {
                start += .milliseconds(16)
            }
        }
    }

    /// - Parameter read: Finds where Mission Control is taking the windows,
    ///   which is slow, so it is called only until there is one to follow.
    mutating func update(
        with windows: [Window],
        at time: ContinuousClock.Instant,
        destinations read: () -> [CGRect]
    ) {
        let hasMoved = windows != self.windows
        self.windows = windows
        // It stays put once in place, whatever the windows do
        guard isClosing || progress < 1 else {
            return
        }
        if followed == nil, !isClosing, hasMoved {
            destinations = destinations.isEmpty ? read() : destinations
            followed = Self.windowToFollow(in: windows, to: destinations)
        }
        measured = followed.flatMap { followed in
            windows.first { $0.id == followed.id }.flatMap { Self.progress(of: $0, to: followed.current) }
        }
        let elapsed = max((time - start) / .seconds(1), 0) * Self.springRate
        let left = (1 + elapsed) * exp(-elapsed)
        let step = remaining > 0 ? left / remaining : 0
        remaining = left
        if let measured, !isClosing || measured < 1 || time - start < Self.patience {
            progress = measured
        } else {
            // A window that never leaves is on a Space being switched away from
            progress = isClosing ? progress * step : 1 - (1 - progress) * step
        }
        if !isClosing, progress > 0.99 {
            progress = 1
        }
    }

    /// The window with the longest trip, among those whose path fits a single
    /// destination. The two lists share no identity.
    static func windowToFollow(in windows: [Window], to destinations: [CGRect]) -> Window? {
        windows.compactMap { window -> Window? in
            // One that stands still is at the start of every path
            guard length(vector(window.current) - vector(window.normal)) > tolerance else {
                return nil
            }
            let matches = destinations.filter { destination in
                travel(Window(id: window.id, normal: window.normal, current: destination)) >= minimumTravel &&
                    (progress(of: window, to: destination) ?? 0) > 0
            }
            return matches.count == 1 ? Window(id: window.id, normal: window.normal, current: matches[0]) : nil
        }
        .max { travel($0) < travel($1) }
    }

    /// How far along the path to its destination a window is, or nil if it is
    /// not on it.
    static func progress(of window: Window, to destination: CGRect) -> Double? {
        let moved = vector(window.current) - vector(window.normal)
        let path = vector(destination) - vector(window.normal)
        let progress = (moved * path).sum() / (path * path).sum()
        guard length(moved - path * progress) <= tolerance else {
            return nil
        }
        // A swipe can pull a window a little too far
        return length(path - moved) <= tolerance ? 1 : min(max(progress, 0), 1)
    }

    private static func travel(_ window: Window) -> Double {
        length(vector(window.current) - vector(window.normal))
    }

    private static func vector(_ frame: CGRect) -> SIMD4<Double> {
        SIMD4(frame.minX, frame.minY, frame.width, frame.height)
    }

    private static func length(_ vector: SIMD4<Double>) -> Double {
        (vector * vector).sum().squareRoot()
    }
}

// MARK: - Artwork

@MainActor
extension MissionControlLabels.Artwork {
    /// Drawn for a Retina display, since a label is never enlarged.
    init?(_ icon: NSImage) {
        let pixels = 2.0
        let width = Int((icon.size.width * pixels).rounded(.up))
        let height = Int((icon.size.height * pixels).rounded(.up))
        guard width > 0, height > 0, let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        bitmap.size = icon.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: CGRect(origin: .zero, size: icon.size))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = bitmap.cgImage else {
            return nil
        }
        self.init(image: image, size: icon.size)
    }
}

// MARK: - Panel

/// A click-through window over one display that draws the names as layers.
/// Accessibility reports where a cell will land rather than where it is,
/// so the layers follow the same curve Mission Control moves it on.
@MainActor
private final class MissionControlLabelsPanel: NSPanel {
    /// Native titles look lighter, but in some languages their highlight is
    /// sized for text this wide. Their digits all have the same width.
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    /// Wide enough to cover the highlight behind the current Space's title
    static let padding = 12.0
    /// Measured from the native highlight on macOS 27.3
    private static let cornerRadius = 5.0
    /// Fitted to the previews' movement as recorded on macOS 27.3
    private static let moveDuration = 0.4
    private static let moveCurve = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)

    private let displayBounds: CGRect
    private var pills: [Int: (background: CALayer, icon: CALayer)] = [:]
    private let highlightCover = CALayer()
    private var shown: [MissionControlLabels.Badge] = []
    private var movingUntil = 0.0
    private var moved = CGVector.zero
    /// Whether the labels are out of view, and so not drawn at all
    private(set) var isClear = false
    /// Labels would slide onto that display instead of out of view
    private let hasDisplayAbove: Bool

    /// The width of the native highlight behind a title.
    static func width(of title: String) -> Double {
        let text = (title as NSString).size(withAttributes: [.font: font]).width
        // Mission Control sets a number that directly follows other characters
        // a quarter em apart, as in Japanese, which measuring leaves out
        let name = title.reversed().drop(while: \.isNumber)
        let isJoined = name.count < title.count && name.first?.isWhitespace == false
        return (text + (isJoined ? font.pointSize / 4 : 0)).rounded(.up) + padding * 2
    }

    init(displayBounds: CGRect) {
        self.displayBounds = displayBounds
        var above: CGDirectDisplayID = 0
        var count: UInt32 = 0
        let strip = CGRect(x: displayBounds.minX, y: displayBounds.minY - 1, width: displayBounds.width, height: 1)
        hasDisplayAbove = CGGetDisplaysWithRect(strip, 1, &above, &count) == .success && count > 0
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        super.init(
            contentRect: CGRect(
                x: displayBounds.minX,
                y: primaryHeight - displayBounds.maxY,
                width: displayBounds.width,
                height: displayBounds.height
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Above Mission Control's own windows, which go up to 20, and below
        // notifications at 23
        level = NSWindow.Level(rawValue: 21)
        // Stationary windows sit out the Mission Control transform
        collectionBehavior = [.stationary, .ignoresCycle]
        contentView?.wantsLayer = true
        highlightCover.cornerRadius = Self.cornerRadius
        contentView?.layer?.addSublayer(highlightCover)
    }

    /// A Space of our own, made once and kept. Windows on it show whichever
    /// Space is active but belong to none, so Mission Control does not draw
    /// them into its previews. It is level with the user's own, which leaves
    /// the order to the window levels.
    private static let overlaySpace: UInt64 = {
        let connection = _CGSDefaultConnection()
        let space = SLSSpaceCreate(connection, 1, nil)
        _ = SLSSpaceSetAbsoluteLevel(connection, space, 0)
        _ = SLSShowSpaces(connection, [space] as CFArray)
        return space
    }()

    private func moveOutsideUserSpaces() {
        // The selector removes the window from user, fullscreen and system Spaces
        _ = SLSSpaceAddWindowsAndRemoveFromSpaces(
            _CGSDefaultConnection(), Self.overlaySpace, [windowNumber] as CFArray, 7
        )
    }

    func present() {
        orderFrontRegardless()
        moveOutsideUserSpaces()
    }

    /// Moves every label at once, to follow the bar as it slides.
    ///
    /// Mission Control ignores a new frame for a stationary window, and what
    /// the window draws can stop showing while it animates. A transform always
    /// works.
    func move(by offset: CGVector) {
        guard offset != moved else {
            return
        }
        moved = offset
        let transform = CGAffineTransform(
            translationX: -displayBounds.minX - offset.dx, y: -displayBounds.minY - offset.dy
        )
        _ = SLSSetWindowTransform(_CGSDefaultConnection(), CGWindowID(windowNumber), transform)
        // Once Mission Control has closed, macOS can show the panel where it was
        // drawn before it is taken away. By then its labels are clear.
        isClear = hasDisplayAbove
            ? offset != .zero
            : MissionControlLabels.isOutOfView(shown.map(\.frame), shift: offset, display: displayBounds)
        alphaValue = isClear ? 0 : 1
    }

    func show(_ badges: [MissionControlLabels.Badge], slides: Bool) {
        guard badges != shown, let root = contentView?.layer else {
            return
        }
        let now = CACurrentMediaTime()
        if slides {
            movingUntil = now + Self.moveDuration
        }
        let animated = now < movingUntil
        shown = badges
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let active = badges.first(where: { $0.highlightCover != nil }), let frame = active.highlightCover {
            highlightCover.frame = localFrame(frame)
            let light = (active.background.usingColorSpace(.genericGray)?.whiteComponent ?? 1) > 0.5
            highlightCover.backgroundColor = NSColor(white: light ? 0.4 : 0.6, alpha: 1).cgColor
        } else {
            highlightCover.frame = .zero
        }
        CATransaction.commit()
        let current = Set(badges.map(\.spaceID))
        for (spaceID, pill) in pills where !current.contains(spaceID) {
            pill.background.removeFromSuperlayer()
            pills[spaceID] = nil
        }
        for badge in badges {
            let known = pills[badge.spaceID]
            let pill = known ?? makePill(in: root)
            pills[badge.spaceID] = pill
            CATransaction.begin()
            if animated, known != nil {
                CATransaction.setAnimationDuration(Self.moveDuration)
                CATransaction.setAnimationTimingFunction(Self.moveCurve)
            } else {
                CATransaction.setDisableActions(true)
            }
            place(pill, for: badge)
            CATransaction.commit()
        }
    }

    private func place(_ pill: (background: CALayer, icon: CALayer), for badge: MissionControlLabels.Badge) {
        pill.icon.contents = badge.artwork.image
        pill.background.backgroundColor = badge.background.cgColor
        pill.background.borderColor = badge.outline?.cgColor
        pill.background.borderWidth = badge.outline == nil ? 0 : Layout.Icon.outlineWidth * badge.scale
        pill.background.frame = localFrame(badge.frame)
        pill.background.cornerRadius = Self.cornerRadius * badge.scale
        // An icon that cannot be shortened shrinks to the label's width
        let scale = min(badge.scale, badge.frame.width / badge.artwork.size.width)
        let size = CGSize(width: badge.artwork.size.width * scale, height: badge.artwork.size.height * scale)
        pill.icon.frame = CGRect(
            x: (badge.frame.width - size.width) / 2,
            y: (badge.frame.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    private func localFrame(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX - displayBounds.minX,
            y: displayBounds.maxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }

    private func makePill(in root: CALayer) -> (background: CALayer, icon: CALayer) {
        let background = CALayer()
        let icon = CALayer()
        icon.contentsGravity = .resizeAspect
        icon.minificationFilter = .trilinear
        background.addSublayer(icon)
        background.masksToBounds = true
        root.addSublayer(background)
        return (background, icon)
    }
}
