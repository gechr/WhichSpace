import AppKit
import Testing
@testable import WhichSpace

@MainActor
struct StatusBarRendererFilterTests {
    private let store: DefaultsStore
    private let testSuite: TestSuite
    private let stub: CGSStub

    init() {
        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
        stub = CGSStub()
    }

    @Test("label template resolves displayed number past a fullscreen space")
    func labelTemplate_usesDisplayedNumber() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: true),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        store.showAllSpaces = true
        store.localSpaceNumbers = true
        // Labels are keyed by fullscreen-inclusive position (3), but the
        // displayed number for that space is its regular index (2)
        SpacePreferences.setLabel("S{#}", forSpace: 3, store: store)

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        #expect(layout.slots.map(\.label) == ["1", "F", "S2"])
    }

    @Test("display minimum precedes slot filtering and preserves click targets")
    func minimumSpacesPerDisplay() throws {
        store.showAllDisplays = true
        store.showAllSpaces = true
        store.hideFullscreenApps = true
        store.minimumSpacesPerDisplay = 2
        stub.activeDisplayIdentifier = "A"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "A", spaces: [(10, false)], activeSpaceID: 10),
            CGSStub.makeDisplay(displayID: "B", spaces: [(20, false), (21, true)], activeSpaceID: 20),
            CGSStub.makeDisplay(displayID: "C", spaces: [(30, false)], activeSpaceID: 30),
            CGSStub.makeDisplay(displayID: "D", spaces: [(40, false), (41, false)], activeSpaceID: 41),
        ]
        let state = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        #expect(state.statusBarLayout().slots.map(\.spaceID) == [40, 41])
        store.countFullscreenApps = true
        let layout = state.statusBarLayout()
        #expect(layout.slots.map(\.spaceID) == [20, 40, 41])
        #expect(layout.slots.map(\.targetSpace) == [2, 4, 5])
        let first = try #require(layout.slots.first)
        let second = try #require(layout.slots.dropFirst().first)
        #expect(first.startX == 0)
        #expect(second.startX == first.width + Layout.displaySeparatorWidth)
        #expect(layout.slot(at: first.width + Layout.displaySeparatorWidth / 2) == nil)
        #expect(layout.targetSpace(at: second.startX + second.width / 2) == 4)

        store.showAllSpaces = false
        #expect(state.statusBarLayout().slots.map(\.spaceID) == [20, 41])
        store.minimumSpacesPerDisplay = 3
        store.keepOneIconVisible = false
        #expect(!state.shouldShowStatusItem)
        #expect(state.statusBarLayout().slots.isEmpty)
        stub.displays[2] = CGSStub.makeDisplay(
            displayID: "C", spaces: [(30, false), (31, false), (32, false)], activeSpaceID: 31
        )
        state.forceSpaceUpdate()
        #expect(state.shouldShowStatusItem)
        #expect(state.statusBarLayout().slots.map(\.spaceID) == [31])
    }

    @Test("the fallback shows just the main display's active Space", arguments: [false, true])
    func fallbackUsesMainDisplay(showAllDisplays: Bool) {
        store.showAllSpaces = true
        store.showAllDisplays = showAllDisplays
        store.minimumSpacesPerDisplay = 4
        stub.activeDisplayIdentifier = "Left"
        stub.screenOrderList = ["Right", "Left"]
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Left", spaces: [(10, false)], activeSpaceID: 10),
            CGSStub.makeDisplay(displayID: "Right", spaces: [(20, false), (21, false)], activeSpaceID: 21),
        ]
        let state = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        for level in IconShrinkLevel.allCases {
            state.shrinkLevel = level
            let layout = state.statusBarLayout()
            #expect(state.shouldShowStatusItem)
            #expect(layout.slots.map(\.spaceID) == [21])
            #expect(layout.slots.map(\.label) == ["3"])
            #expect(layout.targetSpace(at: 0) == 3)
            #expect(!state.clicksSelectIndividualSpaces)
            #expect(state.renderer.fallbackAccessibilityLabel == "3")
        }
        #expect(state.spacePickerEntries().map(\.spaceID) == [20, 21])
        #expect(state.spacePickerEntries().filter(\.isActive).map(\.spaceID) == [21])

        store.minimumSpacesPerDisplay = 1
        state.shrinkLevel = .full
        #expect(state.clicksSelectIndividualSpaces)
    }

    // MARK: - Hidden Spaces

    private func setDisplay(_ displayID: String = "Main", identities: [String], active: Int) {
        stub.activeDisplayIdentifier = displayID
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: displayID,
                uuidSpaces: identities.map { (id: spaceID(of: $0), uuid: $0, isFullscreen: false) },
                activeSpaceID: active
            ),
        ]
    }

    /// "A" is Space 100, "B" is Space 101, and so on, wherever each one sits
    private func spaceID(of identity: String) -> Int {
        100 + Int((identity.unicodeScalars.first?.value ?? 65) - 65)
    }

    @Test("a hidden Space leaves the menu bar and the others keep their numbers")
    func hiddenSpace_leavesNumbersAlone() {
        setDisplay(identities: ["A", "B", "C"], active: 100)
        store.showAllSpaces = true
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)

        #expect(appState.hideSpace(101))
        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "3"])
        #expect(appState.hiddenSpaceIDs == [101])

        appState.showSpace(101)
        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "2", "3"])
        #expect(appState.hiddenSpaceIDs.isEmpty)
    }

    @Test("a hidden Space shows while it is active and hides again once left")
    func hiddenSpace_showsOnlyWhileActive() {
        setDisplay(identities: ["A", "B", "C"], active: 100)
        store.showAllSpaces = true
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        appState.hideSpace(101)

        setDisplay(identities: ["A", "B", "C"], active: 101)
        appState.forceSpaceUpdate()
        #expect(appState.currentSpaceID == 101)
        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 101, 102])

        setDisplay(identities: ["A", "B", "C"], active: 102)
        appState.forceSpaceUpdate()
        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 102])
    }

    @Test("a hidden Space stays hidden when it moves")
    func hiddenSpace_followsReorder() {
        setDisplay(identities: ["A", "B", "C"], active: 100)
        store.showAllSpaces = true
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        appState.hideSpace(101)

        setDisplay(identities: ["A", "C", "B"], active: 100)
        appState.forceSpaceUpdate()

        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 102])
        #expect(appState.hiddenSpaceEntries().map(\.spaceID) == [101])
    }

    @Test("a Space hidden while active keeps its icon until it is left")
    func hiddenSpace_hiddenWhileActive() {
        setDisplay(identities: ["A", "B", "C"], active: 101)
        store.showAllSpaces = true
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)

        #expect(appState.hideSpace(101))
        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 101, 102])

        setDisplay(identities: ["A", "B", "C"], active: 100)
        appState.forceSpaceUpdate()
        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 102])
    }

    @Test("only a Space with an identity can be hidden")
    func canHideSpace_refusesUnidentifiedSpaces() {
        stub.activeDisplayIdentifier = "Left"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Left",
                uuidSpaces: [(100, "A", false), (101, "B", false), (102, nil, false)],
                activeSpaceID: 100
            ),
            CGSStub.makeDisplay(
                displayID: "Right", uuidSpaces: [(200, "C", false), (201, "D", false)], activeSpaceID: 201
            ),
        ]
        store.showAllSpaces = true
        store.showAllDisplays = true
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)

        // 102 has no identity
        #expect([100, 101, 102, 200, 201, 999].filter(appState.canHideSpace) == [100, 101, 200, 201])
        #expect([100, 101, 102, 200, 201].filter(appState.isActiveSpace) == [100, 201])
        #expect(!appState.hideSpace(102))
        #expect(appState.hideSpace(101))
        #expect(!appState.canHideSpace(101))
        #expect(appState.hideSpace(200))
        #expect(appState.statusBarLayout().slots.map(\.spaceID) == [100, 102, 201])
        // Hidden Spaces are listed from every display, under their own names
        #expect(appState.hiddenSpaceEntries().map(\.spaceID) == [101, 200])
        #expect(appState.hiddenSpaceEntries().map(\.title) == ["Desktop 2", "Desktop 4"])

        appState.showAllHiddenSpaces()
        #expect(appState.statusBarLayout().slots.count == 5)
        #expect(appState.hiddenSpaceEntries().isEmpty)
    }

    // MARK: - hideEmptySpaces

    @Test("hideEmptySpaces hides non-active empty spaces")
    func hideEmptySpaces_hidesNonActiveEmptySpaces() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 101
            ),
        ]
        // Only space 101 and 102 have windows
        stub.spacesWithWindowsSet = [101, 102]
        store.showAllSpaces = true
        store.hideEmptySpaces = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        // Space 100 (index 1) is empty and not active => hidden
        // Space 101 (index 2) is active => shown
        // Space 102 (index 3) has windows => shown
        #expect(layout.slots.count == 2)
        #expect(layout.slots.map(\.label) == ["2", "3"])
    }

    @Test("Space changes refresh populated window data off the main thread")
    func spaceChange_refreshesPopulatedWindowDataInBackground() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        stub.spacesWithWindowsSet = [100, 101]
        store.showAllSpaces = true
        store.hideEmptySpaces = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        _ = appState.statusBarLayout()
        #expect(stub.mainThreadSpacesWithWindowsCallCount == 1)

        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                ],
                activeSpaceID: 101
            ),
        ]
        appState.forceSpaceUpdate()
        _ = appState.statusBarLayout()

        #expect(stub.mainThreadSpacesWithWindowsCallCount == 1)
    }

    @Test("window refreshes run one scan at a time")
    func windowRefreshes_runSingleFlight() async {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = makeDisplays(activeSpaceID: 100)
        stub.spacesWithWindowsSet = [100, 101]
        store.showAllSpaces = true
        store.hideEmptySpaces = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        _ = appState.statusBarLayout()
        #expect(stub.spacesWithWindowsCallCount == 1)

        let blocker = DispatchSemaphore(value: 0)
        stub.spacesWithWindowsBlocker = blocker
        defer {
            blocker.signal()
            blocker.signal()
        }

        stub.displays = makeDisplays(activeSpaceID: 101)
        appState.forceSpaceUpdate()
        _ = appState.statusBarLayout()
        await waitForWindowScanCount(2)

        stub.displays = makeDisplays(activeSpaceID: 100)
        appState.forceSpaceUpdate()
        _ = appState.statusBarLayout()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(stub.spacesWithWindowsCallCount == 2)

        blocker.signal()
        await waitForWindowScanCount(3)
    }

    private func makeDisplays(activeSpaceID: Int) -> [NSDictionary] {
        [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                ],
                activeSpaceID: activeSpaceID
            ),
        ]
    }

    private func waitForWindowScanCount(_ expectedCount: Int) async {
        for _ in 0 ..< 100 where stub.spacesWithWindowsCallCount < expectedCount {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(stub.spacesWithWindowsCallCount == expectedCount)
    }

    // MARK: - hideFullscreenApps

    @Test("hideFullscreenApps removes fullscreen spaces")
    func hideFullscreenApps_removesFullscreenSpaces() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: true),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        store.showAllSpaces = true
        store.hideFullscreenApps = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        // Fullscreen space should be hidden
        #expect(layout.slots.count == 2)
        #expect(layout.slots.map(\.label) == ["1", "2"])
    }

    // MARK: - Active Space Always Shown

    @Test("active space is always shown regardless of hideEmptySpaces")
    func activeSpaceAlwaysShown_evenWhenEmpty() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        // No spaces have windows (both are "empty")
        stub.spacesWithWindowsSet = []
        store.showAllSpaces = true
        store.hideEmptySpaces = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        // Active space 100 (index 1) should still be shown even though empty
        #expect(layout.slots.count == 1)
        #expect(layout.slots[0].label == "1")
    }

    @Test("active fullscreen space is still shown when hideFullscreenApps enabled")
    func activeFullscreenSpace_shownWhenHidden() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: true),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 101
            ),
        ]
        store.showAllSpaces = true
        store.hideFullscreenApps = true

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        // Active fullscreen space should still appear
        let labels = layout.slots.map(\.label)
        #expect(labels.contains("F"), "Active fullscreen space should be shown")
    }

    // MARK: - Label Templates

    @Test("label with {#} template resolves to space number")
    func labelTemplateResolvesInLayout() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                    (id: 102, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        store.showAllSpaces = true
        store.spaceLabels = [2: "{#} - Work"]

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        let labels = layout.slots.map(\.label)
        #expect(labels == ["1", "2 - Work", "3"])
    }

    @Test("label with only {#} template shows space number")
    func labelTemplateOnlySpace() {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [
                    (id: 100, isFullscreen: false),
                    (id: 101, isFullscreen: false),
                ],
                activeSpaceID: 100
            ),
        ]
        store.showAllSpaces = true
        store.spaceLabels = [1: "{#}"]

        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let layout = appState.statusBarLayout()

        #expect(layout.slots.first?.label == "1")
    }
}

// MARK: - Shrink Levels

@MainActor
struct StatusBarShrinkLevelTests {
    private let store: DefaultsStore
    private let testSuite: TestSuite
    private let stub: CGSStub

    init() {
        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
        stub = CGSStub()
    }

    private func makeAppState(
        spaces: [(id: Int, isFullscreen: Bool)], activeSpaceID: Int
    ) -> AppState {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: spaces, activeSpaceID: activeSpaceID),
        ]
        return AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
    }

    private static let plainSpaces: [(id: Int, isFullscreen: Bool)] = [
        (id: 100, isFullscreen: false),
        (id: 101, isFullscreen: false),
        (id: 102, isFullscreen: false),
    ]

    @Test("shrinking drops custom labels for the plain Space number")
    func compact_dropsCustomLabels() {
        store.showAllSpaces = true
        store.spaceLabels = [2: "Work"]
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 100)

        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "Work", "3"])

        for level in [IconShrinkLevel.tight, .small] {
            appState.shrinkLevel = level
            let layout = appState.statusBarLayout()
            #expect(layout.slots.map(\.label) == ["1", "Work", "3"])
            let hitWidth = layout.slots.reduce(0) { $0 + $1.width }
            let iconWidth = Double(appState.statusBarIcon.size.width)
            #expect(hitWidth == iconWidth, "Hit width \(hitWidth), image width \(iconWidth)")
        }

        appState.shrinkLevel = .compact
        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "2", "3"])
    }

    @Test("single-icon mode still shrinks a custom label")
    func compact_singleIconModeDropsCustomLabel() {
        store.spaceLabels = [2: "A very long workspace label"]
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 101)
        let fullWidth = appState.statusBarIcon.size.width

        appState.shrinkLevel = .compact

        #expect(appState.statusBarIcon.size.width < fullWidth)
    }

    @Test("every level of the ladder narrows the icon again")
    func levels_narrowTheIconMonotonically() {
        store.showAllDisplays = true
        store.showAllSpaces = true
        store.spaceLabels = [2: "Work"]
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: Self.plainSpaces, activeSpaceID: 100),
            CGSStub.makeDisplay(
                displayID: "Second",
                spaces: [(id: 200, isFullscreen: false), (id: 201, isFullscreen: false)],
                activeSpaceID: 200
            ),
        ]
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)

        let widths = IconShrinkLevel.allCases.map { level -> Double in
            appState.shrinkLevel = level
            return appState.statusBarIcon.size.width
        }

        #expect(widths == widths.sorted(by: >), "each level should be strictly narrower: \(widths)")
        #expect(Set(widths).count == widths.count, "no level should be a no-op: \(widths)")
    }

    @Test("giving up the inactive Spaces leaves one icon per display")
    func activePerDisplay_keepsEveryDisplay() {
        store.showAllDisplays = true
        store.showAllSpaces = true
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: Self.plainSpaces, activeSpaceID: 101),
            CGSStub.makeDisplay(
                displayID: "Second",
                spaces: [(id: 200, isFullscreen: false), (id: 201, isFullscreen: false)],
                activeSpaceID: 201
            ),
        ]
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)

        appState.shrinkLevel = .activePerDisplay

        // One slot per display, each naming the Space that display is on
        let slots = appState.statusBarLayout().slots
        #expect(slots.count == 2)
        #expect(slots.map(\.spaceID) == [101, 201])
    }

    @Test("a compact numeral respects tighter user padding", arguments: [0.0, 10.0, 25.0])
    func compact_respectsTighterPadding(padding: Double) {
        store.paddingScale = padding
        store.showAllSpaces = true
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 100)
        let fullWidth = appState.statusBarIcon.size.width

        appState.shrinkLevel = .tight
        #expect(appState.statusBarIcon.size.width == fullWidth)
        appState.shrinkLevel = .compact
        #expect(appState.statusBarIcon.size.width <= fullWidth)
    }

    @Test("shrinking drops padding but keeps every Space")
    func compact_keepsEverySpace() {
        store.showAllSpaces = true
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 100)
        let full = appState.statusBarIcon.size.width

        appState.shrinkLevel = .compact

        #expect(appState.statusBarLayout().slots.count == 3)
        #expect(appState.statusBarIcon.size.width < full)
    }

    @Test("shrinking drops inactive fullscreen Spaces")
    func compact_dropsInactiveFullscreenSpaces() {
        store.showAllSpaces = true
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
                (id: 102, isFullscreen: false),
            ],
            activeSpaceID: 100
        )

        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "F", "2"])

        for level in [IconShrinkLevel.tight, .small] {
            appState.shrinkLevel = level
            let layout = appState.statusBarLayout()
            #expect(layout.slots.map(\.label) == ["1", "F", "2"])
            let hitWidth = layout.slots.reduce(0) { $0 + $1.width }
            let iconWidth = Double(appState.statusBarIcon.size.width)
            #expect(hitWidth == iconWidth, "Hit width \(hitWidth), image width \(iconWidth)")
        }

        appState.shrinkLevel = .compact
        #expect(appState.statusBarLayout().slots.map(\.label) == ["1", "2"])
    }

    @Test("an active fullscreen Space survives shrinking")
    func compact_keepsActiveFullscreenSpace() {
        store.showAllSpaces = true
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
            ],
            activeSpaceID: 101
        )

        appState.shrinkLevel = .compact

        #expect(appState.statusBarLayout().slots.map(\.label).contains("F"))
    }

    @Test("collapsing to the current Space reports no slots so the picker takes over")
    func currentOnly_reportsNoSlots() {
        store.showAllSpaces = true
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 101)

        #expect(!appState.statusBarLayout().slots.isEmpty)

        appState.shrinkLevel = .currentOnly

        // An empty layout is what routes a left click to showSpacePickerMenu,
        // which is the only way to reach the other Spaces while collapsed
        #expect(appState.statusBarLayout().slots.isEmpty)
        #expect(appState.spacePickerEntries().count == 3)
    }

    @Test("collapsing gives up the other displays last")
    func currentOnly_collapsesAcrossDisplays() {
        store.showAllDisplays = true
        store.showAllSpaces = true
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(
                displayID: "Main",
                spaces: [(id: 100, isFullscreen: false), (id: 101, isFullscreen: false)],
                activeSpaceID: 100
            ),
            CGSStub.makeDisplay(
                displayID: "Second",
                spaces: [(id: 200, isFullscreen: false), (id: 201, isFullscreen: false)],
                activeSpaceID: 200
            ),
        ]
        let appState = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let full = appState.statusBarIcon.size.width

        appState.shrinkLevel = .currentOnly

        #expect(appState.statusBarLayout().slots.isEmpty)
        #expect(appState.statusBarIcon.size.width < full)
    }

    @Test("the icon cache serves each level separately")
    func levels_cacheIndependently() {
        store.showAllSpaces = true
        let appState = makeAppState(spaces: Self.plainSpaces, activeSpaceID: 100)

        let full = appState.statusBarIcon
        appState.shrinkLevel = .compact
        _ = appState.statusBarIcon
        appState.shrinkLevel = .full

        #expect(appState.statusBarIcon.size.width == full.size.width)
    }
}

// MARK: - Space Picker Menu

@MainActor
struct SpacePickerTests {
    @Test("only other applications can own a fullscreen Space during teardown")
    func fullscreenOwnerCandidates() {
        func window(_ id: Int, pid: pid_t) -> [String: Any] {
            [kCGWindowLayer as String: 0, kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid]
        }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let panel = window(18, pid: currentPID)
        let transition = window(35, pid: 82)
        let other = window(29, pid: 67)
        let runningApps: Set<pid_t> = [currentPID, 67]
        let candidates = FullscreenSpaceOwners.candidates(in: [transition, panel, other], runningAppPIDs: runningApps)
        #expect(candidates.map(\.pid) == [67])
        #expect(candidates.map(\.windows) == [[29]])
        #expect(FullscreenSpaceOwners.candidates(in: [transition, panel], runningAppPIDs: runningApps).isEmpty)
    }

    @Test("Mission Control's own windows are not Space content")
    func missionControlWindowsAreNotContent() {
        func window(_ id: Int, pid: pid_t, layer: Int = 0, width: Double = 173, height: Double = 30) -> [String: Any] {
            [
                kCGWindowLayer as String: layer,
                kCGWindowNumber as String: id,
                kCGWindowOwnerPID as String: pid,
                kCGWindowBounds as String: ["Width": width, "Height": height],
            ]
        }
        let windows = [
            window(1, pid: 82),
            window(2, pid: 67),
            window(3, pid: 82, width: 553, height: 367),
            window(4, pid: 67, layer: 3),
            window(5, pid: 67, width: 5),
            window(6, pid: 68),
        ]
        let content = SpaceContentWindows.qualifying(in: windows, excluding: [82])
        #expect(content.map(\.id) == [2, 6])
        #expect(content.map(\.pid) == [67, 68])
    }

    @Test(
        "scans skip the processes that draw Mission Control",
        arguments: ["com.apple.WindowManager", "com.apple.dock"]
    )
    func missionControlProcessesAreExcluded(bundleID: String) {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        // Neither process is guaranteed on a CI runner
        guard let pid = app?.processIdentifier else {
            return
        }
        let window: [String: Any] = [
            kCGWindowLayer as String: 0,
            kCGWindowNumber as String: 1,
            kCGWindowOwnerPID as String: pid,
            kCGWindowBounds as String: ["Width": 173.0, "Height": 30.0],
        ]
        #expect(SpaceContentWindows.qualifying(in: [window]).isEmpty)
        #expect(FullscreenSpaceOwners.candidates(in: [window], runningAppPIDs: [pid]).isEmpty)
    }

    private let store: DefaultsStore
    private let testSuite: TestSuite
    private let stub: CGSStub

    init() {
        testSuite = TestSuiteFactory.createSuite()
        store = DefaultsStore(suite: testSuite.suite)
        stub = CGSStub()
    }

    private func makeAppState(
        spaces: [(id: Int, isFullscreen: Bool)], activeSpaceID: Int
    ) -> AppState {
        stub.activeDisplayIdentifier = "Main"
        stub.displays = [
            CGSStub.makeDisplay(displayID: "Main", spaces: spaces, activeSpaceID: activeSpaceID),
        ]
        return AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
    }

    @Test("picker lists every space with the active one marked")
    func entriesListAllSpaces() {
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: false),
                (id: 102, isFullscreen: false),
            ],
            activeSpaceID: 101
        )

        let entries = appState.spacePickerEntries()

        #expect(entries.map(\.isActive) == [false, true, false])
        #expect(entries.map(\.targetSpace) == [1, 2, 3])
        #expect(entries.map(\.spaceID) == [100, 101, 102])
        #expect(entries.map(\.title) == (1 ... 3).map {
            String(format: Localization.labelDesktopNumber, $0)
        })
        #expect(entries.map(\.keyEquivalent) == ["1", "2", "3"])
    }

    @Test("picker rows keep the Desktop name beside an icon that shows the custom label")
    func entriesKeepDesktopNames() {
        store.spaceLabels = [0: "Desk {#}", 1: "Shared"]
        store.displaySpaceLabels = ["Main": [1: "Draft", 2: "Fullscreen", 4: ""]]
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
                (id: 102, isFullscreen: false),
                (id: 103, isFullscreen: false),
            ],
            activeSpaceID: 100
        )

        let entries = appState.spacePickerEntries()

        let names = (1 ... 3).map { String(format: Localization.labelDesktopNumber, $0) }
        #expect(entries.map(\.title) == [names[0], "", names[1], names[2]])
        #expect(entries.map(\.keyEquivalent) == ["1", "", "2", "3"])
    }

    @Test("picker extends bare shortcuts past nine desktops without counting fullscreen spaces")
    func extendedShortcuts() {
        var spaces = (1 ... 16).map { (id: $0, isFullscreen: false) }
        spaces.insert((id: 100, isFullscreen: true), at: 9)
        let appState = makeAppState(spaces: spaces, activeSpaceID: 10)
        let entries = appState.spacePickerEntries()
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: entries,
            style: .name,
            emptyIndicator: .text,
            target: NSObject()
        )
        let desktopItems = menu.items.filter { ($0.representedObject as? SpacePickerEntry)?.targetSpace != nil }

        #expect(desktopItems.count == 16)
        #expect(desktopItems[8].keyEquivalent == "9")
        #expect(desktopItems[9].keyEquivalent == "0")
        #expect(desktopItems[10].keyEquivalent == "a")
        #expect(desktopItems[15].keyEquivalent == "f")
        #expect(Set(desktopItems.map(\.keyEquivalent)).count == 16)
        #expect(desktopItems.allSatisfy { $0.keyEquivalentModifierMask.rawValue == 0 })
        #expect(menu.items[9].keyEquivalent.isEmpty)
        #expect((desktopItems[9].representedObject as? SpacePickerEntry)?.spaceID == 10)
    }

    @Test("picker ignores hide filters so hidden spaces stay reachable")
    func entriesIgnoreHideFilters() {
        store.hideEmptySpaces = true
        store.hideFullscreenApps = true
        stub.spacesWithWindowsSet = [100]
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
                (id: 102, isFullscreen: false),
            ],
            activeSpaceID: 100
        )

        let entries = appState.spacePickerEntries()

        #expect(entries.count == 3)
        #expect(entries.map(\.spaceID) == [100, 101, 102])
    }

    @Test("fullscreen spaces have no target space and take the owning app's name")
    func fullscreenEntryHasNoTargetSpace() {
        let pid = ProcessInfo.processInfo.processIdentifier
        stub.fullscreenOwnerPIDsMap = [101: pid]
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
            ],
            activeSpaceID: 100
        )

        let entries = appState.spacePickerEntries()

        #expect(entries.count == 2)
        #expect(entries[1].targetSpace == nil)
        #expect(entries[1].title == (NSRunningApplication.current.localizedName ?? ""))
        #expect(entries[1].keyEquivalent.isEmpty)
    }

    @Test("Split View resolves both tiles from left to right without a window scan")
    func splitViewIconUsesBothTiles() throws {
        store.fullscreenIconStyle = .appIcon
        stub.activeDisplayIdentifier = "Main"
        let tiles: [[String: Any]] = [
            ["pid": ProcessInfo.processInfo.processIdentifier, "TileRect": ["X": -600]],
            ["pid": 43, "TileRect": ["X": 900]],
            ["pid": 52, "TileRect": ["X": 0]],
        ]
        let display: NSDictionary = [
            "Display Identifier": "Main",
            "Current Space": ["ManagedSpaceID": 62],
            "Spaces": [["ManagedSpaceID": 62, "TileLayoutManager": ["TileSpaces": tiles]]],
        ]
        stub.displays = [display]
        let state = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        var owners: [pid_t] = []
        state.renderer.fullscreenAppIconResolver = { pid in
            owners.append(pid)
            return NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                (pid == 52 ? NSColor.red : NSColor.blue).setFill()
                rect.fill()
                return true
            }
        }
        let entries = state.spacePickerEntries()
        #expect(entries.map(\.spaceID) == [62])
        let first = try #require(entries.first?.icon)
        state.renderer.invalidateIconCache()
        #expect(state.spacePickerEntries().first?.icon === first)
        store.sizeScale = 80
        let smaller = try #require(state.spacePickerEntries().first?.icon)
        #expect(smaller.size.width < first.size.width)
        store.sizeScale = 100
        #expect(state.spacePickerEntries().first?.icon === first)
        #expect(owners == [52, 43])
        #expect(stub.fullscreenOwnerPIDsCallCount == 0)
    }

    @Test("Split View shows one title and icon per app", arguments: [true, false], [true, false])
    func splitViewAppIdentity(sameProcess: Bool, sharedBundle: Bool) async {
        let owners: [pid_t] = [.max, sameProcess ? .max : .max - 1]
        let count = sameProcess || sharedBundle ? 1 : 2
        store.fullscreenIconStyle = .appIcon
        stub.activeDisplayIdentifier = "Main"
        let tiles: [[String: Any]] = owners.enumerated().map { ["pid": $0.element, "TileRect": ["X": $0.offset]] }
        let display: NSDictionary = [
            "Display Identifier": "Main",
            "Current Space": ["ManagedSpaceID": 35],
            "Spaces": [["ManagedSpaceID": 35, "TileLayoutManager": ["TileSpaces": tiles]]],
        ]
        stub.displays = [display]
        let state = AppState(displaySpaceProvider: stub, skipObservers: true, store: store)
        let bundle: (pid_t) -> String? = { _ in sharedBundle ? "example.editor" : nil }
        let titles = await state.fullscreenShortcutTitles(
            for: state.fullscreenShortcutTargets,
            bundleIdentifier: bundle
        ) { _ in "Editor" }
        #expect(titles[35] == (count == 1 ? "Editor" : "Editor + Editor"))

        state.renderer.fullscreenAppIconResolver = { _ in NSImage(size: NSSize(width: 16, height: 16)) }
        #expect(state.renderer.fullscreenAppIcons(forSpaceID: 35, bundleIdentifier: bundle).count == count)
    }

    @Test("a lone Desktop keeps the bare Mission Control name")
    func loneDesktopStaysUnnumbered() {
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
            ],
            activeSpaceID: 100
        )

        let entries = appState.spacePickerEntries()

        #expect(entries[0].title == Localization.labelDesktop)
    }

    @Test("fullscreen spaces with no known owner stay untitled")
    func fullscreenEntryWithoutOwnerHasNoTitle() {
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
            ],
            activeSpaceID: 100
        )

        let entries = appState.spacePickerEntries()

        #expect(entries[1].title.isEmpty)
    }

    @Test("built menu carries icons, titles, checkmark, and entries for the action")
    func builtMenuMatchesEntries() {
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: false),
            ],
            activeSpaceID: 101
        )
        let entries = appState.spacePickerEntries()
        let target = NSObject()

        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: entries,
            style: .both,
            emptyIndicator: .none,
            target: target
        )

        #expect(menu.items.count == 3)
        let spaceItems = Array(menu.items.prefix(2))
        // No occupancy configured and no indicator, so the combined style
        // stays on the plain titles
        #expect(spaceItems.allSatisfy { $0.attributedTitle == nil })
        #expect(spaceItems.map(\.state) == [.off, .on])
        #expect(spaceItems.map(\.title) == (1 ... 2).map {
            String(format: Localization.labelDesktopNumber, $0)
        })
        #expect(spaceItems.map(\.keyEquivalent) == ["1", "2"])
        #expect(spaceItems.allSatisfy { $0.keyEquivalentModifierMask.rawValue == 0 })
        #expect(spaceItems.allSatisfy { $0.image != nil })
        #expect(spaceItems.allSatisfy { $0.target === target })
        #expect(spaceItems.allSatisfy {
            $0.action == #selector(ActionHandler.switchToPickedSpace(_:))
        })
        #expect(spaceItems.compactMap { ($0.representedObject as? SpacePickerEntry)?.spaceID } == [100, 101])
        // The hidden item claims Cmd+, during menu tracking so the shortcut
        // opens the real settings window rather than the blank Settings scene
        let settingsItem = menu.items[2]
        #expect(settingsItem.isHidden)
        #expect(settingsItem.keyEquivalent == ",")
        #expect(settingsItem.keyEquivalentModifierMask == [.command])
        #expect(settingsItem.action == #selector(ActionHandler.openSettingsWindow))
    }

    @Test("capped splits an ordered list at the app-icon limit")
    func cappedSplitsAtLimit() {
        let (under, underOverflow) = StatusBarRenderer.capped([1, 2], limit: 5)
        #expect(under == [1, 2])
        #expect(underOverflow == 0)

        let (exact, exactOverflow) = StatusBarRenderer.capped([1, 2, 3], limit: 3)
        #expect(exact == [1, 2, 3])
        #expect(exactOverflow == 0)

        let (over, overOverflow) = StatusBarRenderer.capped([1, 2, 3, 4, 5], limit: 2)
        #expect(over == [1, 2])
        #expect(overOverflow == 3)

        let (empty, emptyOverflow) = StatusBarRenderer.capped([Int](), limit: 2)
        #expect(empty.isEmpty)
        #expect(emptyOverflow == 0)
    }

    @Test("entries carry app icons frontmost first, fullscreen rows stay empty")
    func entriesCarryAppIcons() {
        stub.windowOwnerPIDsMap = [100: [11, 22]]
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: true),
            ],
            activeSpaceID: 100
        )
        var resolvedPIDs: [pid_t] = []
        appState.renderer.appOwnerResolver = \.self
        appState.renderer.appIconResolver = { pid in
            resolvedPIDs.append(pid)
            return NSImage()
        }

        let entries = appState.spacePickerEntries()

        #expect(resolvedPIDs == [11, 22])
        #expect(entries[0].appIcons.count == 2)
        #expect(entries[0].overflowCount == 0)
        #expect(entries[1].appIcons.isEmpty)
        #expect(entries[1].overflowCount == 0)
    }

    @Test("apps beyond the cap fold into the overflow count")
    func overflowCountsBeyondCap() {
        store.spacePickerMaxAppIcons = 2
        stub.windowOwnerPIDsMap = [100: [1, 2, 3, 4, 5]]
        let appState = makeAppState(spaces: [(id: 100, isFullscreen: false)], activeSpaceID: 100)
        appState.renderer.appOwnerResolver = \.self
        appState.renderer.appIconResolver = { _ in NSImage() }

        let entries = appState.spacePickerEntries()

        #expect(entries[0].appIcons.count == 2)
        #expect(entries[0].overflowCount == 3)
    }

    @Test("apps without a resolvable icon do not burn cap slots")
    func unresolvedIconsSkipCapSlots() {
        store.spacePickerMaxAppIcons = 2
        stub.windowOwnerPIDsMap = [100: [1, 2, 3]]
        let appState = makeAppState(spaces: [(id: 100, isFullscreen: false)], activeSpaceID: 100)
        appState.renderer.appOwnerResolver = \.self
        appState.renderer.appIconResolver = { pid in pid == 1 ? nil : NSImage() }

        let entries = appState.spacePickerEntries()

        #expect(entries[0].appIcons.count == 2)
        #expect(entries[0].overflowCount == 0)
    }

    @Test("a helper's windows show its main app once per Space")
    func helperWindowsShowMainApp() {
        store.spacePickerMaxAppIcons = 2
        // 12 is a helper of 11, and 22 owns the frontmost window on Space 100
        stub.windowOwnerPIDsMap = [100: [22, 12, 11], 101: [12]]
        let appState = makeAppState(
            spaces: [
                (id: 100, isFullscreen: false),
                (id: 101, isFullscreen: false),
            ],
            activeSpaceID: 100
        )
        var resolvedPIDs: [pid_t] = []
        appState.renderer.appOwnerResolver = { pid in pid == 12 ? 11 : pid }
        appState.renderer.appIconResolver = { pid in
            resolvedPIDs.append(pid)
            return NSImage()
        }

        let entries = appState.spacePickerEntries()

        #expect(resolvedPIDs == [22, 11, 11])
        #expect(entries[0].appIcons.count == 2)
        #expect(entries[0].overflowCount == 0)
        #expect(entries[1].appIcons.count == 1)
    }

    @Test("a helper matches the most specific bundle ID it extends")
    func helperMainBundleID() {
        let helper = "com.example.app.helper"

        #expect(StatusBarRenderer.mainBundleID(forHelper: helper, among: ["com.example.app"]) == "com.example.app")
        #expect(
            StatusBarRenderer.mainBundleID(forHelper: helper, among: ["com.example", "com.example.app", "com"])
                == "com.example.app"
        )
        // Case is ignored, and the candidate keeps its own spelling
        #expect(
            StatusBarRenderer.mainBundleID(forHelper: helper, among: ["com.example", "com.example.App"])
                == "com.example.App"
        )
        // A shared prefix has to end at a component boundary
        #expect(StatusBarRenderer.mainBundleID(forHelper: helper, among: ["com.example.ap", helper]) == nil)
        #expect(StatusBarRenderer.mainBundleID(forHelper: helper, among: []) == nil)
    }

    @Test("styles without app icons skip the window scan")
    func stylesWithoutAppIconsSkipScan() {
        stub.windowOwnerPIDsMap = [100: [1]]
        let appState = makeAppState(spaces: [(id: 100, isFullscreen: false)], activeSpaceID: 100)

        store.spacePickerStyle = .none
        _ = appState.spacePickerEntries()
        #expect(stub.windowOwnerPIDsCallCount == 0)

        store.spacePickerStyle = .name
        _ = appState.spacePickerEntries()
        #expect(stub.windowOwnerPIDsCallCount == 0)

        store.spacePickerStyle = .icons
        _ = appState.spacePickerEntries()
        #expect(stub.windowOwnerPIDsCallCount == 1)
    }

    @Test("a sticky window does not attribute its app to every Space")
    func stickyWindowFiltering() {
        // Window 50 sits on every Space, window 51 only on Space 2
        let owners = CGSDisplaySpaceProvider.resolveWindowOwners(
            appWindows: [(pid: 5, windowIDs: [50, 51])],
            spaceIDs: [1, 2, 3]
        ) { windows in
            windows == [51] ? [2] : [1, 2, 3]
        }

        #expect(owners == [2: [5]])
    }

    @Test("an app with one window per Space keeps them all")
    func everywhereAppSurvivesStickyFilter() {
        let spacesByWindow = [61: [1], 62: [2], 63: [3]]
        let owners = CGSDisplaySpaceProvider.resolveWindowOwners(
            appWindows: [(pid: 7, windowIDs: [61, 62, 63])],
            spaceIDs: [1, 2, 3]
        ) { windows in
            windows.count == 1 ? spacesByWindow[windows[0]] ?? [] : [1, 2, 3]
        }

        #expect(owners == [1: [7], 2: [7], 3: [7]])
    }

    @Test("a single requested Space skips the sticky filter")
    func singleSpaceSkipsStickyFilter() {
        var queries = 0
        let owners = CGSDisplaySpaceProvider.resolveWindowOwners(
            appWindows: [(pid: 5, windowIDs: [50])],
            spaceIDs: [1]
        ) { _ in
            queries += 1
            return [1, 2, 3]
        }

        #expect(owners == [1: [5]])
        #expect(queries == 1)
    }

    @Test("ordered-in, minimized, and hidden windows occupy their Space")
    func spaceOccupantKeepsLiveWindows() {
        // Ordered in: a normal window on any Space
        #expect(CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0x2, tags: 0x300_0001_0048_2001))
        // Minimized to the Dock: attribute cleared, tag bit 60 set
        #expect(CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0, tags: 0x1300_0001_0048_0001))
        // Minimized tag on older macOS releases: bit 58
        #expect(CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0, tags: 0x400_0000_0000_0000))
        // Hidden app: attribute cleared, tag bit 39 set
        #expect(CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0, tags: 0x300_0081_0048_0001))
    }

    @Test("a closed window kept alive by its app does not occupy a Space")
    func spaceOccupantDropsClosedWindows() {
        // A never-released closed window clears the ordered-in attribute
        // and carries none of the minimized or hidden tags
        #expect(!CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0, tags: 0x300_0001_0048_0001))
        #expect(!CGSDisplaySpaceProvider.isSpaceOccupant(attributes: 0, tags: 0x1_0008_0001))
    }

    @Test("owners keep the front-to-back app order per Space")
    func ownersKeepAppOrder() {
        let owners = CGSDisplaySpaceProvider.resolveWindowOwners(
            appWindows: [(pid: 9, windowIDs: [90]), (pid: 8, windowIDs: [80])],
            spaceIDs: [1, 2]
        ) { _ in [1] }

        #expect(owners == [1: [9, 8]])
    }

    private func makeEntry(
        targetSpace: Int? = 1,
        appIcons: [NSImage] = [],
        overflowCount: Int = 0
    ) -> SpacePickerEntry {
        SpacePickerEntry(
            icon: NSImage(),
            title: "Desktop 1",
            keyEquivalent: "1",
            isActive: false,
            targetSpace: targetSpace,
            spaceID: 100,
            appIcons: appIcons,
            overflowCount: overflowCount
        )
    }

    private func attachmentCount(_ string: NSAttributedString?) -> Int {
        guard let string else {
            return 0
        }
        var count = 0
        string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, _, _ in
            if value != nil {
                count += 1
            }
        }
        return count
    }

    @Test("attributed titles follow the picker style")
    func attributedTitlesFollowStyle() {
        let entry = makeEntry(appIcons: [NSImage(), NSImage()])

        #expect(MenuBuilder.attributedTitle(for: entry, style: .name, emptyIndicator: .text) == nil)

        let fullscreen = makeEntry(targetSpace: nil, appIcons: [NSImage()])
        #expect(MenuBuilder.attributedTitle(for: fullscreen, style: .icons, emptyIndicator: .none) == nil)
        #expect(MenuBuilder.attributedTitle(for: fullscreen, style: .both, emptyIndicator: .none) == nil)

        let both = MenuBuilder.attributedTitle(for: entry, style: .both, emptyIndicator: .text)
        #expect(both?.string.hasPrefix("Desktop 1") == true)
        #expect(attachmentCount(both) == 2)

        let iconsOnly = MenuBuilder.attributedTitle(for: entry, style: .icons, emptyIndicator: .text)
        #expect(iconsOnly?.string.contains("Desktop") == false)
        #expect(attachmentCount(iconsOnly) == 2)
    }

    @Test("empty Spaces show a dim indicator in icons mode", arguments: [
        (SpacePickerEmptyIndicator.text, Localization.labelPickerEmpty),
        (.dash, "\u{2014}"),
    ])
    func emptySpacesShowIndicatorInIconsMode(indicator: SpacePickerEmptyIndicator, expected: String) {
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: [makeEntry()],
            style: .icons,
            emptyIndicator: indicator,
            target: NSObject()
        )

        let title = menu.items[0].attributedTitle
        #expect(title?.string == expected)
        let color = title?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        #expect(color == .secondaryLabelColor)
        // The indicator does not name the Space, so the row keeps the
        // Desktop name as a tooltip
        #expect(menu.items[0].toolTip == "Desktop 1")
    }

    @Test("no indicator blanks empty Spaces alone and keeps the name as a tooltip")
    func noIndicatorBlanksEmptySpaces() {
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: [makeEntry(), makeEntry(appIcons: [NSImage()])],
            style: .icons,
            emptyIndicator: .none,
            target: NSObject()
        )

        #expect(menu.items[0].title.isEmpty)
        #expect(menu.items[0].attributedTitle == nil)
        #expect(menu.items[0].toolTip == "Desktop 1")
        #expect(attachmentCount(menu.items[1].attributedTitle) == 1)
    }

    #if compiler(>=6.4)
        @Test("every row keeps its Space icon visible", arguments: SpacePickerStyle.allCases)
        func rowsKeepSpaceIconVisible(style: SpacePickerStyle) {
            guard #available(macOS 27, *) else {
                return
            }
            let menu = MenuBuilder.buildSpacePickerMenu(
                entries: [makeEntry(), makeEntry(appIcons: [NSImage()]), makeEntry(targetSpace: nil)],
                style: style,
                emptyIndicator: .text,
                target: NSObject()
            )

            let rows = menu.items.filter { $0.representedObject is SpacePickerEntry }
            #expect(rows.count == 3)
            #expect(rows.allSatisfy { $0.image != nil })
            #expect(rows.allSatisfy { $0.preferredImageVisibility == .visible })
        }
    #endif

    @Test("empty Spaces show their name and a dim indicator in the combined mode", arguments: [
        (SpacePickerEmptyIndicator.text, Localization.labelPickerEmpty),
        (.dash, "\u{2014}"),
    ])
    func emptySpacesShowNameAndIndicatorInCombinedMode(indicator: SpacePickerEmptyIndicator, expected: String) {
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: [makeEntry()],
            style: .both,
            emptyIndicator: indicator,
            target: NSObject()
        )

        let title = menu.items[0].attributedTitle
        #expect(title?.string == "Desktop 1  " + expected)
        // The name keeps the menu's own color, so only the indicator is dim
        let name = title?.attribute(.foregroundColor, at: 0, effectiveRange: nil)
        #expect(name == nil)
        let color = title?.attribute(.foregroundColor, at: "Desktop 1  ".count, effectiveRange: nil) as? NSColor
        #expect(color == .secondaryLabelColor)
        #expect(menu.items[0].toolTip == nil)
    }

    @Test("no indicator leaves empty Spaces with their plain name in the combined mode")
    func noIndicatorKeepsNameInCombinedMode() {
        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: [makeEntry()],
            style: .both,
            emptyIndicator: .none,
            target: NSObject()
        )

        #expect(menu.items[0].title == "Desktop 1")
        #expect(menu.items[0].attributedTitle == nil)
    }

    @Test("the none style blanks every row and keeps the name as a tooltip")
    func noneStyleBlanksAllRows() {
        let withIcons = makeEntry(appIcons: [NSImage()])

        let title = MenuBuilder.attributedTitle(for: withIcons, style: .none, emptyIndicator: .text)
        #expect(title?.string.isEmpty == true)

        let menu = MenuBuilder.buildSpacePickerMenu(
            entries: [withIcons],
            style: .none,
            emptyIndicator: .text,
            target: NSObject()
        )
        #expect(menu.items[0].title.isEmpty)
        #expect(menu.items[0].attributedTitle == nil)
        #expect(menu.items[0].toolTip == "Desktop 1")
    }

    @Test("overflow appends a +N suffix")
    func overflowAppendsSuffix() {
        let entry = makeEntry(appIcons: [NSImage()], overflowCount: 3)

        let title = MenuBuilder.attributedTitle(for: entry, style: .both, emptyIndicator: .text)

        #expect(title?.string.hasSuffix(" +3") == true)
    }
}
