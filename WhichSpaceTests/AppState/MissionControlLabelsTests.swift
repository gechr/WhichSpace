import AppKit
import Testing
@testable import WhichSpace

@Suite("Mission Control labels")
@MainActor
struct MissionControlLabelsTests {
    private func entries(_ spaceIDs: [Int], labels: [String]) -> [SpaceEntry] {
        DisplaySpaceInfo(displayID: "A", labels: labels, spaceIDs: spaceIDs).entries
    }

    /// Cells carry their centre as the origin, as macOS 27 reports them.
    private func cells(_ count: Int, pitch: Double = 200) -> [MissionControlLabels.Cell] {
        (0 ..< count).map {
            MissionControlLabels.Cell(
                title: "Desktop \($0 + 1)",
                frame: CGRect(x: 300 + Double($0) * pitch, y: 100, width: 180, height: 120)
            )
        }
    }

    private func bar(_ cells: [MissionControlLabels.Cell]) -> MissionControlLabels.Bar {
        MissionControlLabels.Bar(displayID: nil, cells: cells)
    }

    /// A look whose icon is as wide as asked, or as the room it is given.
    private func look(width: Double) -> MissionControlLabels.Look {
        MissionControlLabels.Look(background: .black) { room in
            MissionControlLabels.Artwork(NSImage(size: CGSize(width: min(width, room), height: 22)))
        }
    }

    private func badges(
        _ cells: [MissionControlLabels.Cell],
        _ entries: [SpaceEntry],
        look: (Int) -> MissionControlLabels.Look?
    ) -> [MissionControlLabels.Badge] {
        MissionControlLabels.badges(bar: bar(cells), entries: entries, look: look)
    }

    @Test("every Desktop gets a badge but a full-screen Space does not")
    func onlyDesktops() {
        let spaces = entries([10, 11, 12], labels: ["1", Labels.fullscreen, "2"])
        let result = badges(cells(3), spaces) { _ in look(width: 30) }
        #expect(result.map(\.spaceID) == [10, 12])
        #expect(result.map(\.frame.midX) == [300, 700])
    }

    @Test("a Desktop without a label shows its menu bar number", arguments: IconStyle.allCases)
    func numberFollowsMenuBar(style: IconStyle) throws {
        let testSuite = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(testSuite) }
        let store = DefaultsStore(suite: testSuite.suite)
        let stub = CGSStub()
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: [(id: 100, isFullscreen: false)], activeSpaceID: 100),
        ]
        let faint = SpaceColors(foreground: .red, background: .blue.withAlphaComponent(0.2))
        store.spaceIconStyles = [1: style]
        store.spaceColors = [1: faint]
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let labels = MissionControlLabels(appState: appState)

        let look = try #require(labels.look(ofSpace: 100))
        let darkMode = appState.menuBarDarkModeEnabled
        let solid = MissionControlLabels.opaque(faint, style: style, darkMode: darkMode)
        let shade = MissionControlLabels.shade(custom: solid, style: style, darkMode: darkMode)
        #expect(look.background == shade.background)
        #expect(look.background.alphaComponent == 1)
        #expect(look.outline == shade.outline)

        var overrides = IconPreviewOverrides()
        overrides.colors = solid
        overrides.labelStyle = shade.outline == nil ? nil : .transparent
        let icon = appState.renderer.settingsIcon(
            forSpace: 1, display: "Main", darkMode: darkMode, overrides: overrides
        )
        let expected = try #require(MissionControlLabels.Artwork(icon))
        // Never shortened, however little room there is
        let drawn = try #require(look.artwork(1))
        #expect(drawn.size == expected.size)
        #expect(drawn.image.dataProvider?.data == expected.image.dataProvider?.data)
    }

    @Test("a badge sits at the bottom of its cell")
    func sitsAtCellBottom() throws {
        let expanded = MissionControlLabels.Bar(displayID: nil, cells: cells(1), isLive: true)
        let result = MissionControlLabels.badges(bar: expanded, entries: entries([10], labels: ["1"])) { _ in
            look(width: 30)
        }
        // The cell spans 40 to 160 from the top of the screen
        let frame = try #require(result.first?.frame)
        #expect((140 ... 145).contains(frame.minY))
        #expect(frame.maxY <= 161)
        #expect(frame.midX == 300)
    }

    @Test("a narrow icon still covers the native title")
    func narrowIconCoversTitle() {
        let spaces = entries([10], labels: ["1"])
        let short = badges(cells(1), spaces) { _ in look(width: 5) }
        let native = badges(cells(1), spaces) { _ in look(width: 20) }
        #expect(short.first?.frame.width == native.first?.frame.width)
    }

    @Test("collapsed badges never overlap, however long the label")
    func collapsedBadgesNeverOverlap() {
        let spaces = entries([10, 11, 12, 13], labels: ["1", "2", "3", "4"])
        let result = badges(cells(4, pitch: 88), spaces) { _ in look(width: 500) }
        #expect(result.count == 4)
        for (left, right) in zip(result, result.dropFirst()) {
            #expect(left.frame.maxX < right.frame.minX)
        }
    }

    @Test("a crowded active label leaves space for both neighbours", arguments: [40.0, 62.5, 76.0, 88.0])
    func crowdedLabels(pitch: Double) throws {
        let spaces = entries([20, 21, 22], labels: ["1", "2", "3"])
        let result = MissionControlLabels.badges(
            bar: bar(cells(3, pitch: pitch)), entries: spaces, activeSpaceID: 21
        ) { _ in look(width: 300) }
        try #require(result.count == 3)
        for (left, right) in zip(result, result.dropFirst()) {
            #expect(right.frame.minX - left.frame.maxX == 2)
        }
        for badge in result {
            #expect(badge.artwork.size.width <= badge.frame.width)
        }
    }

    @Test("a collapsed label covers the native highlight", arguments: [1, 4])
    func collapsedCoversHighlight(count: Int) throws {
        let spaces = entries(Array(10 ..< 10 + count), labels: (1 ... count).map(String.init))
        let result = badges(cells(count, pitch: 88), spaces) { _ in look(width: 5) }
        let frame = try #require(result.first?.frame)
        // The highlight fills the last 24 points of the cell, which ends at 160
        #expect(frame.minY < 136)
        #expect(frame.maxY > 160)
    }

    @Test("collapsed labels have even gaps, whichever Space is active", arguments: [10, 11, 12, 13])
    func evenGaps(active: Int) {
        // As macOS 27.3 places 4 Desktops
        let centres = [377.5, 465.5, 555, 645]
        let bar = bar(centres.enumerated().map { index, centre in
            MissionControlLabels.Cell(
                title: "Desktop \(index + 1)", frame: CGRect(x: centre, y: -32.5, width: 150, height: 129)
            )
        })
        let spaces = entries([10, 11, 12, 13], labels: ["1", "2", "3", "4"])
        let frames = MissionControlLabels.badges(bar: bar, entries: spaces, activeSpaceID: active) { _ in
            look(width: 5)
        }
        .map(\.frame)
        #expect(frames.count == 4)
        let gaps = zip(frames, frames.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps == [2, 2, 2])
        // On whole pixels of a Retina display, and centred as near as they allow
        #expect(frames.flatMap { [$0.minX * 2, $0.maxX * 2] }.allSatisfy { $0 == $0.rounded() })
        // The current label takes a little room from those beside it
        #expect(zip(frames, centres).allSatisfy { abs($0.midX - $1) <= 1.5 })
    }

    @Test("the current label covers the native highlight itself when the titles leave room", arguments: [0, 1, 3])
    func currentLabelCoversHighlight(active: Int) {
        let spaces = entries([10, 11, 12, 13], labels: ["1", "2", "3", "4"])
        let cells = cells(4, pitch: 88)
        let result = MissionControlLabels.badges(
            bar: bar(cells), entries: spaces, activeSpaceID: spaces[active].id
        ) { _ in look(width: 5) }
        #expect(result.allSatisfy { $0.highlightCover == nil })
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = (cells[active].title as NSString).size(withAttributes: [.font: font]).width
        #expect(result[active].frame.width >= text + 24 + 2)
    }

    @Test("the backing never shows beside the first or last label", arguments: [0, 2])
    func noBackingBesideOuterLabels(active: Int) throws {
        let spaces = entries([10, 11, 12], labels: ["1", "2", "3"])
        let cells = cells(3, pitch: 50)
        let result = MissionControlLabels.badges(
            bar: bar(cells), entries: spaces, activeSpaceID: spaces[active].id
        ) { _ in look(width: 5) }
        let cover = try #require(result[active].highlightCover)
        let labels = result.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        #expect(cover.minX > labels.minX)
        #expect(cover.maxX < labels.maxX)
        // The label reaches past the highlight on its free side instead
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = (cells[active].title as NSString).size(withAttributes: [.font: font]).width
        let centre = cells[active].frame.minX
        let free = active == 0 ? centre - labels.minX : labels.maxX - centre
        #expect(free >= text / 2 + 12 + 1)
    }

    @Test("a neighbour whose title would show keeps its room", arguments: ["Desktop 10", ""])
    func neighbourKeepsTitleCovered(title: String) throws {
        let spaces = entries([10, 11, 12], labels: ["1", "2", "3"])
        var cells = cells(3, pitch: 80)
        cells[2] = MissionControlLabels.Cell(title: title, frame: cells[2].frame)
        let result = MissionControlLabels.badges(bar: bar(cells), entries: spaces, activeSpaceID: 11) { _ in
            look(width: 5)
        }
        let frames = result.map(\.frame)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $1.minX - $0.maxX == 2 })
        // Halfway between the titles, with the gap backed on that side only
        #expect(frames[2].minX == 421)
        #expect(frames[1].minX < 341)
        let cover = try #require(result[1].highlightCover)
        #expect(cover.minX > frames[1].minX)
        #expect(cover.maxX > frames[2].minX)
    }

    @Test("the backing covers the entire native highlight behind crowded labels")
    func highlightCoverSpansGaps() throws {
        let spaces = entries([10, 11, 12], labels: ["1", "2", "3"])
        let result = MissionControlLabels.badges(
            bar: bar(cells(3, pitch: 50)), entries: spaces, activeSpaceID: 11
        ) { _ in look(width: 5) }
        let cover = try #require(result[1].highlightCover)
        #expect(cover.midX == result[1].frame.midX)
        #expect(result[0].highlightCover == nil)
        #expect(result[2].highlightCover == nil)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = ("Desktop 2" as NSString).size(withAttributes: [.font: font]).width
        // The backing extends past the highlight's 12 points of padding
        #expect(cover.width >= text + 24 + 2)
        #expect(result.map(\.frame.midX) == [300, 350, 400])
    }

    @Test("a number that follows its name directly gets the gap Mission Control adds")
    func joinedNumberIsWider() throws {
        func width(_ title: String) throws -> Double {
            let cell = MissionControlLabels.Cell(title: title, frame: CGRect(x: 300, y: 100, width: 180, height: 120))
            let result = MissionControlLabels.badges(
                bar: bar([cell]), entries: entries([10], labels: ["1"]), activeSpaceID: 10
            ) { _ in look(width: 5) }
            return try #require(result.first).frame.width
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = ("デスクトップ1" as NSString).size(withAttributes: [.font: font]).width
        // The highlight reaches 12 points past the text on each side, and the label 2 more
        #expect(try width("デスクトップ1") >= text + 28 + font.pointSize / 4)
        // A label keeps its width when a lone Desktop gets its number
        #expect(try width("Desktop") == width("Desktop 1"))
        #expect(try width("Desktop 1") == width("Desktop 11"))
        // Every digit takes the same room
        #expect(try width("Desktop 11") == width("Desktop 16"))
    }

    @Test("dropping a Desktop refreshes the order even when the count stays the same")
    func refreshAfterDrop() {
        let suite = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(suite) }
        let store = DefaultsStore(suite: suite.suite)
        let stub = CGSStub()
        stub.activeDisplayIdentifier = "Main"
        func display(_ ids: [Int]) -> NSDictionary {
            CGSStub.makeDisplay(displayID: "Main", uuidSpaces: ids.map { ($0, String($0), false) }, activeSpaceID: 31)
        }
        stub.displays = [display([31, 32, 33])]
        let state = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let labels = MissionControlLabels(appState: state)
        let bars = [bar(cells(3))]
        store.spaceLabels = [2: "Notes"]
        stub.displays = [display([32, 31, 33])]
        labels.updateSpacesIfStale(bars, pressed: true)
        #expect(state.spaceTarget(forSpaceID: 31)?.position == 1)
        labels.updateSpacesIfStale(bars, pressed: false)
        #expect(state.spaceTarget(forSpaceID: 31)?.position == 2)
        #expect(store.spaceLabels[1] == "Notes")
    }

    @Test("the labels wait for a new Desktop that the bar does not show yet")
    func waitsForNewDesktop() {
        let suite = TestSuiteFactory.createSuite()
        defer { TestSuiteFactory.destroySuite(suite) }
        let stub = CGSStub()
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: [(31, false), (32, false)], activeSpaceID: 31),
        ]
        let state = AppState(
            displaySpaceProvider: stub, skipObservers: true, store: DefaultsStore(suite: suite.suite)
        )
        let labels = MissionControlLabels(appState: state)
        #expect(!labels.matchesSpaces([bar(cells(1))]))
        #expect(labels.matchesSpaces([bar(cells(2))]))
    }

    @Test("a bar that disagrees with the snapshot is skipped")
    func countMismatch() {
        #expect(badges(cells(3), entries([10, 11], labels: ["1", "2"])) { _ in look(width: 30) }.isEmpty)
    }

    @Test("the background is opaque in every style, even with clear colours", arguments: IconStyle.allCases, [
        true, false,
    ])
    func backgroundsAreOpaque(style: IconStyle, darkMode: Bool) {
        let clear = SpaceColors(foreground: .clear, background: .clear)
        let faint = SpaceColors(foreground: .red, background: .blue.withAlphaComponent(0.2))
        for custom in [nil, clear, faint] {
            let solid = custom.map { MissionControlLabels.opaque($0, style: style, darkMode: darkMode) }
            let shade = MissionControlLabels.shade(custom: solid, style: style, darkMode: darkMode)
            #expect(shade.background.alphaComponent == 1)
            #expect(shade.outline?.alphaComponent ?? 1 == 1)
            #expect(solid?.foreground.alphaComponent ?? 1 == 1)
        }
    }

    @Test("knockout labels contrast with the actual pill")
    func knockoutText() {
        let dark = SpaceColors(foreground: .clear, background: .black)
        let light = SpaceColors(foreground: .clear, background: .white)
        #expect(MissionControlLabels.opaque(dark, style: .square, darkMode: false).foreground == .white)
        #expect(MissionControlLabels.opaque(light, style: .square, darkMode: true).foreground == .black)
        #expect(MissionControlLabels.opaque(light, style: .squareOutline, darkMode: true).foreground == .white)
        #expect(MissionControlLabels.opaque(dark, style: .transparent, darkMode: false).foreground == .black)
    }

    @Test("a filled style fills the label and an outline runs around it")
    func shadeFollowsStyle() {
        let blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
        let custom = SpaceColors(foreground: .white, background: blue)
        let filled = MissionControlLabels.shade(custom: custom, style: .square, darkMode: true)
        #expect(filled.background.blueComponent > 0.99 && filled.background.redComponent < 0.01)
        #expect(filled.outline == nil)
        let outline = MissionControlLabels.shade(custom: custom, style: .squareOutline, darkMode: true)
        #expect(outline.background.blueComponent < 0.5)
        #expect(outline.outline == blue)
    }

    @Test("labels follow the previews once each cell has one")
    func followsPreviews() throws {
        let bar = bar(cells(2))
        // Listed out of order and scaled, with an unrelated window among them
        let previews = [
            CGRect(x: 400, y: 10, width: 180, height: 120),
            CGRect(x: 0, y: 0, width: 50, height: 50),
            CGRect(x: 200, y: 40, width: 90, height: 60),
        ]
        let live = try #require(MissionControlLabels.live(bar, previews: previews))
        #expect(live.isLive)
        #expect(live.cells.map(\.title) == ["Desktop 1", "Desktop 2"])
        #expect(live.cells.map(\.frame.minX) == [245, 490])
        #expect(MissionControlLabels.live(bar, previews: [previews[0]]) == nil)
        #expect(MissionControlLabels.live(bar, previews: [])?.isLive == false)
    }

    @Test("a label shrinks with its preview but stays readable and within it")
    func scalesWithPreview() throws {
        let previews = [CGRect(x: 0, y: 77, width: 54, height: 36), CGRect(x: 60, y: 35, width: 193.5, height: 129)]
        let live = try #require(MissionControlLabels.live(bar(cells(2)), previews: previews))
        let slots = MissionControlLabels.titleSlots(in: live)
        #expect(slots.map(\.scale) == [0.7, 1])
        #expect(slots[0].frame.height < slots[1].frame.height)
        for (slot, preview) in zip(slots, previews) {
            #expect(slot.frame.minX > preview.minX)
            #expect(slot.frame.maxX < preview.maxX)
        }
    }

    @Test("a partly magnified preview covers both edges of the native title")
    func magnifiedTitleCoverage() throws {
        let cell = MissionControlLabels.Cell(title: "Desktop 3", frame: CGRect(x: 200, y: 80, width: 144, height: 108))
        let bar = MissionControlLabels.Bar(displayID: nil, cells: [cell], isLive: true)
        let frame = try #require(MissionControlLabels.titleSlots(in: bar).first?.frame)
        // On a 1× display the title reaches 18 points above the bottom and ends 4 points above it.
        #expect(frame.minY <= 116)
        #expect(frame.maxY >= 130)
    }

    @Test("labels slide when the row does and jump when the pointer resizes it")
    func slidesWithRow() {
        func row(_ frames: [(x: Double, width: Double)]) -> MissionControlLabels.Bar {
            MissionControlLabels.Bar(
                displayID: nil,
                cells: frames.map {
                    MissionControlLabels.Cell(title: "", frame: CGRect(x: $0.x, y: 100, width: $0.width, height: 80))
                }
            )
        }
        let start = row([(100, 90), (200, 90)])
        #expect(MissionControlLabels.slides(from: start, to: row([(88, 90), (188, 90)])))
        #expect(MissionControlLabels.slides(from: start, to: row([(50, 90), (150, 90), (250, 90)])))
        #expect(!MissionControlLabels.slides(from: start, to: row([(60, 90), (240, 150)])))
        #expect(!MissionControlLabels.slides(from: start, to: start))
        #expect(!MissionControlLabels.slides(from: nil, to: start))
    }

    /// The previews of a bar, all moved by the same amount.
    private func previews(of bar: MissionControlLabels.Bar, dx: Double = 0, dy: Double = 0) -> [CGRect] {
        bar.cells.map { cell in
            CGRect(
                x: cell.frame.minX - cell.frame.width / 2 + dx,
                y: cell.frame.minY - cell.frame.height / 2 + dy,
                width: cell.frame.width,
                height: cell.frame.height
            )
        }
    }

    /// Where labels go as the bar comes in, all the way from the previews.
    private func placement(
        of bar: MissionControlLabels.Bar, previews: [CGRect]
    ) throws -> MissionControlLabels.Placement {
        let live = try #require(MissionControlLabels.live(bar, previews: previews))
        return MissionControlLabels.place(live, for: bar, in: MissionControlSlide(start: .now))
    }

    @Test("previews that slide in together are drawn in place, and the panel moved")
    func slidesIn() throws {
        let bar = bar(cells(3))
        let sliding = try placement(of: bar, previews: previews(of: bar, dx: 20, dy: -35))
        #expect(sliding.bar.cells == bar.cells)
        #expect(sliding.shift == CGVector(dx: 20, dy: -35))
        // Around the pointer they come in from both sides
        var spreading = previews(of: bar, dy: -35)
        spreading[0].origin.x += 30
        spreading[2].origin.x -= 30
        #expect(try placement(of: bar, previews: spreading).shift == CGVector(dx: 0, dy: -35))
    }

    @Test("previews that do not slide together are followed one by one", arguments: 0 ..< 3)
    func followsEachPreview(moved: Int) throws {
        let bar = bar(cells(3))
        var dragged = previews(of: bar)
        dragged[moved] = dragged[moved].offsetBy(dx: 15, dy: -50)
        let result = try placement(of: bar, previews: dragged)
        #expect(result.shift == .zero)
        #expect(result.bar.cells.map(\.frame.minY) == (0 ..< 3).map { $0 == moved ? 50 : 100 })
        #expect(try placement(of: bar, previews: previews(of: bar, dx: 20)).shift == .zero)
    }

    @Test("a collapsed bar moves with the slide")
    func movesWithSlide() {
        let collapsed = MissionControlLabels.Bar(displayID: nil, cells: cells(3), height: 40)
        let slide = MissionControlSlide(start: .now)
        #expect(MissionControlLabels.place(collapsed, for: collapsed, in: slide).shift.dy == -44)
    }

    @Test("a bar leaves with its previews, but not with the one that opens", arguments: 0 ..< 3)
    func leavesWithPreviews(opened: Int) {
        let bar = MissionControlLabels.Bar(displayID: nil, cells: cells(3), isLive: true, height: 146)
        var leaving = previews(of: bar, dx: 20, dy: -35)
        leaving[opened] = CGRect(x: 0, y: 0, width: 1200, height: 800)
        #expect(MissionControlLabels.departure(of: bar, previews: leaving) == CGVector(dx: 20, dy: -35))
        #expect(MissionControlLabels.departure(of: bar, previews: previews(of: bar, dy: 0.5)) == .zero)
        #expect(MissionControlLabels.departure(of: bar, previews: []) == nil)
        // Those of a display above this one
        #expect(MissionControlLabels.departure(of: bar, previews: previews(of: bar, dy: -900)) == nil)
    }

    @Test("previews put back in place after leaving are not followed")
    func ignoresReset() {
        let bar = MissionControlLabels.Bar(displayID: nil, cells: cells(4), isLive: true, height: 146)
        let reset = MissionControlLabels.departure(of: bar, previews: previews(of: bar))
        #expect(reset == .zero)
        #expect(MissionControlLabels.isReset(.zero, isClear: true))
        // Labels still in view follow a bar that has yet to move, and any
        // follow one that a swipe is bringing back
        #expect(!MissionControlLabels.isReset(.zero, isClear: false))
        #expect(!MissionControlLabels.isReset(CGVector(dx: 0, dy: -90), isClear: true))
    }

    @Test("labels count as out of view once every one is past the top of the display")
    func outOfView() {
        let display = CGRect(x: 0, y: 100, width: 1440, height: 900)
        let frames = [CGRect(x: 0, y: 230, width: 80, height: 18), CGRect(x: 90, y: 234, width: 80, height: 18)]
        func isOut(_ dy: Double) -> Bool {
            MissionControlLabels.isOutOfView(frames, shift: CGVector(dx: 0, dy: dy), display: display)
        }
        #expect(!isOut(0))
        // The lower label still shows
        #expect(!isOut(-150))
        #expect(isOut(-152))
    }

    @Test("previews stacked in the corner are not followed", arguments: [1, 2, 3])
    func ignoresStackedPreviews(count: Int) {
        let bar = bar((0 ..< count).map { index in
            MissionControlLabels.Cell(
                title: "Desktop", frame: CGRect(x: 470 + Double(index) * 200, y: 100, width: 180, height: 120)
            )
        })
        let stacked = [CGRect](repeating: CGRect(x: 0, y: 0, width: 180, height: 120), count: count)
        #expect(MissionControlLabels.live(bar, previews: stacked) == nil)
        #expect(MissionControlLabels.live(bar, previews: previews(of: bar))?.isLive == true)
    }
}

@Suite("Mission Control slide")
struct MissionControlSlideTests {
    private typealias Slide = MissionControlSlide

    private let start = ContinuousClock.now
    private let normal = CGRect(x: 40, y: 30, width: 880, height: 500)
    private let destination = CGRect(x: 20, y: 430, width: 440, height: 250)

    /// A window part of the way from one frame to another.
    private func window(
        _ normal: CGRect, to destination: CGRect, at progress: Double, id: CGWindowID = 1
    ) -> Slide.Window {
        func between(_ from: Double, _ to: Double) -> Double {
            (from + (to - from) * progress).rounded()
        }
        return Slide.Window(id: id, normal: normal, current: CGRect(
            x: between(normal.minX, destination.minX),
            y: between(normal.minY, destination.minY),
            width: between(normal.width, destination.width),
            height: between(normal.height, destination.height)
        ))
    }

    private func moving(_ progress: Double) -> [Slide.Window] {
        [window(normal, to: destination, at: progress)]
    }

    @Test("the bar is as far along as the window", arguments: [0.05, 0.2, 0.5, 0.8, 1])
    func followsWindow(expected: Double) {
        let other = CGRect(x: 500, y: 330, width: 440, height: 250)
        var slide = Slide(start: start)
        slide.update(with: moving(expected), at: start) { [destination] in [other, destination] }
        #expect(abs(slide.progress - expected) < 0.01)
    }

    @Test("a window that stays put is not followed")
    func ignoresIdleWindow() {
        let idle = CGRect(x: 1600, y: 900, width: 440, height: 250)
        let windows = [window(idle, to: idle, at: 0, id: 2)] + moving(0.5)
        #expect(Slide.windowToFollow(in: windows, to: [destination, idle])?.id == 1)
        #expect(Slide.windowToFollow(in: [windows[0]], to: [destination, idle]) == nil)
    }

    @Test("a window whose path fits two destinations is not followed")
    func ignoresAmbiguousWindow() {
        let row = CGRect(x: 40, y: 30, width: 400, height: 300)
        let windows = [window(row, to: row.offsetBy(dx: 400, dy: 0), at: 0.5)]
        let destinations = [row.offsetBy(dx: 200, dy: 0), row.offsetBy(dx: 400, dy: 0)]
        #expect(Slide.windowToFollow(in: windows, to: destinations) == nil)
    }

    @Test("a window that moves the other way is not followed")
    func ignoresOppositeWindow() {
        let row = CGRect(x: 540, y: 30, width: 400, height: 300)
        let window = Slide.Window(id: 1, normal: row, current: row.offsetBy(dx: -100, dy: 0))
        #expect(Slide.windowToFollow(in: [window], to: [row.offsetBy(dx: 200, dy: 0)]) == nil)
    }

    @Test("losing the window after a very long swipe finishes cleanly")
    func finishesLongSwipe() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        slide.turn(closing: true, at: start + .seconds(1))
        slide.update(with: moving(0.5), at: start + .seconds(60)) { [] }
        slide.update(with: [], at: start + .seconds(61)) { [] }
        #expect(slide.progress == 0)
    }

    @Test("the destinations are read only until there is a window to follow")
    func readsOnce() {
        var slide = Slide(start: start)
        var reads = 0
        for progress in [0.1, 0.4, 0.7, 1] {
            slide.update(with: moving(progress), at: start) { [destination] in
                reads += 1
                return [destination]
            }
        }
        #expect(reads == 1)
    }

    @Test("the labels stay in place while Mission Control is open, whatever the windows do")
    func staysInPlace() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        for windows in [moving(0.7), [], [window(normal, to: destination, at: 0.3, id: 9)]] {
            slide.update(with: windows, at: start + .seconds(1)) { [] }
            #expect(slide.progress == 1)
        }
    }

    @Test("closing follows a swipe out, held for any time, and back in")
    func followsSwipe() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        slide.turn(closing: true, at: start + .seconds(1))
        for (progress, time) in [(0.8, 1.1), (0.4, 2.0), (0.4, 9.0), (0.6, 9.1)] {
            slide.update(with: moving(progress), at: start + .seconds(time)) { [] }
            #expect(abs(slide.progress - progress) < 0.01)
            #expect(slide.isHeld)
        }
        slide.turn(closing: false, at: start + .seconds(9.2))
        slide.update(with: moving(1), at: start + .seconds(9.3)) { [] }
        #expect(slide.progress == 1)
    }

    @Test("closing waits a moment for the window to leave, and then goes without it")
    func waitsForWindow() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        slide.turn(closing: true, at: start + .seconds(1))
        slide.update(with: moving(1), at: start + .seconds(1.05)) { [] }
        #expect(slide.progress == 1)
        slide.update(with: moving(1), at: start + .seconds(1.3)) { [] }
        #expect(slide.progress < 0.1)
    }

    @Test("a window pulled past its destination keeps the bar in place")
    func toleratesOvershoot() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        slide.turn(closing: true, at: start + .seconds(1))
        slide.update(with: moving(1.08), at: start + .seconds(1)) { [] }
        #expect(slide.progress > 0.99)
        #expect(slide.isHeld)
    }

    @Test("without a window the bar slides in and out smoothly")
    func slidesWithoutWindows() {
        var slide = Slide(start: start)
        var last = 0.0
        for frame in 1 ... 30 {
            slide.update(with: [], at: start + .milliseconds(16) * frame) { [] }
            #expect(slide.progress >= last)
            last = slide.progress
        }
        #expect(last == 1)
        slide.turn(closing: true, at: start + .seconds(1))
        slide.update(with: [], at: start + .seconds(1.02)) { [] }
        // Accessibility drops the bar before the first frame moves.
        #expect((0.97 ..< 1).contains(slide.progress))
        slide.update(with: [], at: start + .seconds(1.5)) { [] }
        #expect(slide.progress < 0.01)
    }

    @Test("losing sight of the window does not make the labels jump")
    func carriesOn() {
        var slide = Slide(start: start)
        slide.update(with: moving(1), at: start) { [destination] in [destination] }
        slide.turn(closing: true, at: start + .seconds(1))
        slide.update(with: moving(0.5), at: start + .seconds(1.05)) { [] }
        slide.update(with: [], at: start + .seconds(1.051)) { [] }
        #expect((0.45 ... 0.5).contains(slide.progress))
    }
}
