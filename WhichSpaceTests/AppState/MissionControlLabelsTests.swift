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

    @Test("a collapsed label covers the native highlight", arguments: [1, 4])
    func collapsedCoversHighlight(count: Int) throws {
        let spaces = entries(Array(10 ..< 10 + count), labels: (1 ... count).map(String.init))
        let result = badges(cells(count, pitch: 88), spaces) { _ in look(width: 5) }
        let frame = try #require(result.first?.frame)
        // The highlight fills the last 24 points of the cell, which ends at 160
        #expect(frame.minY < 136)
        #expect(frame.maxY > 160)
    }

    @Test("the active Space's label outgrows a crowded cell, as the native highlight does")
    func activeLabelIgnoresCrowding() {
        let spaces = entries([10, 11, 12], labels: ["1", "2", "3"])
        let result = MissionControlLabels.badges(
            bar: bar(cells(3, pitch: 50)), entries: spaces, activeSpaceID: 11
        ) { _ in look(width: 5) }
        #expect(result.map(\.isOnTop) == [false, true, false])
        #expect(result.map { $0.frame.width > 50 } == [false, true, false])
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let text = ("Desktop 2" as NSString).size(withAttributes: [.font: font]).width
        // The highlight reaches 12 points past the text, and the label further still
        #expect(result[1].frame.width >= text + 24 + 4)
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
        #expect(try width("Desktop") < 82)
        // Every digit takes the same room
        #expect(try width("Desktop 11") == width("Desktop 16"))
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
}
