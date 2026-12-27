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
        /// Whether to draw this over its neighbours, which the native
        /// highlight can reach into
        var isOnTop = false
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
    /// How long to keep looking for a Spaces bar that is not there
    private static let idleTimeout = Duration.seconds(1)
    private static let fadeDuration = 0.15
    /// The native title's strip while the bar shows only titles, where the
    /// current Space's is highlighted
    private nonisolated static let collapsedTitleHeight = 24.0
    /// How far a label reaches past the native highlight, so that its smoothed
    /// corners lie outside those underneath. The highlight can sit half a
    /// point off centre and be a point wider than measured, so the sides need
    /// more.
    private nonisolated static let highlightMargin = CGSize(width: 2, height: 0.5)
    /// How much narrower a label can be without a highlight to hide, which
    /// leaves a gap beside the one that has it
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
    private var pendingLook: Task<Void, Never>?
    private var panels: [CGDirectDisplayID: MissionControlLabelsPanel] = [:]
    /// Icons drawn since Mission Control opened, by Space and label length.
    /// The labels move on every frame, but their icons rarely change.
    private var artworks: [Int: [Int: Artwork]] = [:]
    private var artworkDisplays: [DisplaySpaceInfo] = []
    private var artworkRevision = 0
    private var artworkDarkMode = false
    private var drawnBars: [CGDirectDisplayID: Bar] = [:]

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

    /// Follows the Spaces bar until it has been gone for a while. The
    /// event only says when to look, so a stray one draws nothing and a
    /// missed close cannot strand a badge.
    private func startTracking() {
        guard appState.store.showLabelsInMissionControl, tracking == nil else {
            return
        }
        tracking = Task { [weak self] in
            let clock = ContinuousClock()
            var lastSeen = clock.now
            var lastRead: ContinuousClock.Instant?
            var bars: [Bar] = []
            var unsettledSince: ContinuousClock.Instant?
            defer {
                self?.hide()
                self?.tracking = nil
            }
            while !Task.isCancelled, clock.now - lastSeen < Self.idleTimeout {
                guard let self, appState.store.showLabelsInMissionControl else {
                    break
                }
                if lastRead.map({ clock.now - $0 >= Self.barInterval }) ?? true {
                    bars = MissionControlSpacesBar.bars()
                    lastRead = clock.now
                    updateSpacesIfStale(bars)
                }
                if bars.isEmpty {
                    hide()
                } else {
                    lastSeen = clock.now
                    let previews = Self.previewFrames()
                    let live = bars.map { Self.live($0, previews: previews) }
                    if !live.contains(nil) {
                        unsettledSince = nil
                        draw(live.compactMap(\.self))
                    } else if let since = unsettledSince, clock.now - since > Self.settleTimeout {
                        // They never agreed, so trust Accessibility
                        draw(zip(live, bars).map { $0 ?? $1 })
                    } else {
                        unsettledSince = unsettledSince ?? clock.now
                    }
                }
                try? await Task.sleep(for: bars.isEmpty ? Self.barInterval : Self.trackingInterval)
            }
        }
    }

    /// Reads the Spaces again when Mission Control shows a different number.
    /// The change event can trail the bar, which would drop every label.
    private func updateSpacesIfStale(_ bars: [Bar]) {
        let shown = bars.reduce(0) { $0 + $1.cells.count }
        let known = appState.allDisplaysSpaceInfo.reduce(0) { $0 + $1.entries.count }
        if shown > 0, shown != known {
            appState.forceSpaceUpdate()
        }
    }

    /// Where the previews are on screen right now. Each is a window of its own
    /// while the bar is expanded, so this follows Mission Control's animation.
    private static func previewFrames() -> [CGRect] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == previewLayer,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary
            else {
                return nil
            }
            return CGRect(dictionaryRepresentation: bounds)
        }
    }

    private func hide() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels = [:]
        artworks = [:]
        artworkDisplays = []
        drawnBars = [:]
    }

    // MARK: - Drawing

    private func draw(_ bars: [Bar]) {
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
            let bar = SpaceCloser.displayGroup(
                for: displayID,
                in: bars,
                displayCount: displays.count,
                groupDisplayID: \.displayID
            )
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
                panel.fadeIn(over: Self.fadeDuration)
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
    /// while there are previews but not one for each cell.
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
        guard own.count == bar.cells.count else {
            return nil
        }
        let cells = zip(bar.cells, own).map { cell, preview in
            Cell(
                title: cell.title,
                frame: CGRect(x: preview.midX, y: preview.midY, width: preview.width, height: preview.height)
            )
        }
        return Bar(displayID: bar.displayID, cells: cells, isLive: true)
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
        return zip(entries, zip(bar.cells, titleSlots(in: bar))).compactMap { entry, pair in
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
            let native = MissionControlLabelsPanel.width(of: cell.title) +
                (isHighlighted ? highlightMargin.width : -plainInset) * 2
            let wanted = slot.scale * max(artwork.size.width, native)
            let width = min(wanted, isHighlighted ? max(slot.frame.width, native) : slot.frame.width)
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
                isOnTop: isHighlighted
            )
        }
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
    /// both follow the preview. While the bar is collapsed, the distance
    /// between neighbours limits the width instead.
    nonisolated static func titleSlots(in bar: Bar) -> [(frame: CGRect, scale: Double)] {
        let cells = bar.cells.map(\.frame)
        let collapsed = isCollapsed(bar)
        let pitch = zip(cells, cells.dropFirst()).map { $1.minX - $0.minX }.min() ?? .infinity
        return cells.map { cell in
            let bottom = cell.minY + cell.height / 2
            guard !collapsed else {
                let width = min(cell.width, pitch) - titleSpacing
                let frame = CGRect(
                    x: cell.minX - width / 2,
                    y: bottom - collapsedTitleHeight - highlightMargin.height,
                    width: width,
                    height: collapsedTitleHeight + highlightMargin.height * 2
                )
                return (frame, 1)
            }
            let cellScale = cell.height / fullCellHeight
            let scale = min(max(cellScale, minimumScale), 1)
            let width = cell.width - titleSpacing
            let frame = CGRect(
                x: cell.minX - width / 2,
                y: bottom - expandedTitleInset * cellScale,
                width: width,
                height: expandedTitleHeight * scale
            )
            return (frame, scale)
        }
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
    private static let padding = 12.0
    /// Measured from the native highlight on macOS 27.3
    private static let cornerRadius = 5.0
    /// Fitted to the previews' movement as recorded on macOS 27.3
    private static let moveDuration = 0.4
    private static let moveCurve = CAMediaTimingFunction(controlPoints: 0.215, 0.61, 0.355, 1)

    private let displayBounds: CGRect
    private var pills: [Int: (background: CALayer, icon: CALayer)] = [:]
    private var shown: [MissionControlLabels.Badge] = []
    private var movingUntil = 0.0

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

    func fadeIn(over duration: Double) {
        alphaValue = 0
        orderFrontRegardless()
        moveOutsideUserSpaces()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = 1
        }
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
        pill.background.frame = CGRect(
            x: badge.frame.minX - displayBounds.minX,
            y: displayBounds.maxY - badge.frame.maxY,
            width: badge.frame.width,
            height: badge.frame.height
        )
        pill.background.cornerRadius = Self.cornerRadius * badge.scale
        pill.background.zPosition = badge.isOnTop ? 1 : 0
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
