import AppKit
import Testing
@testable import WhichSpace

@MainActor
struct SpaceReorderTests {
    private func display(_ ids: [Int], active: Int = 41, type: Int = 0, name: String = "Main") -> NSDictionary {
        [
            "Display Identifier": name,
            "Current Space": ["ManagedSpaceID": active],
            "Spaces": ids.map { ["ManagedSpaceID": $0, "type": type] },
        ]
    }

    private var layout: StatusBarLayout {
        StatusBarLayout(slots: [
            StatusBarIconSlot(startX: 0, width: 20, label: "1", targetSpace: 1, spaceID: 41),
            StatusBarIconSlot(startX: 20, width: 24, label: "3", targetSpace: 3, spaceID: 48),
        ])
    }

    @Test func fullMenuBarHeightAcceptsPressAndRelease() {
        let area = ReorderHitArea(
            icon: CGRect(x: 125, y: 475, width: 70, height: 20),
            screen: CGRect(x: 0, y: 0, width: 800, height: 500)
        )
        for y in [470, 471, 485, 498, 500] {
            #expect(area.contains(CGPoint(x: 150, y: y)))
        }
        #expect(!area.contains(CGPoint(x: 150, y: 469)))
        #expect(!area.contains(CGPoint(x: 195, y: 500)))
        #expect(!area.contains(CGPoint(x: 124, y: 500)))
    }

    @Test func outsidePressDoesNotWaitForMainThread() {
        let state = AppState(
            displaySpaceProvider: CGSStub(),
            skipObservers: true,
            store: DefaultsStore(suite: TestSuiteFactory.createSuite().suite)
        )
        let controller = SpaceReorder(appState: state, read: { _ in nil }, move: { _, _, _ in false })
        let tap = ReorderEventTap(controller: controller)
        let area = ReorderHitArea(
            icon: CGRect(x: 20, y: 478, width: 90, height: 20),
            screen: CGRect(x: 0, y: 0, width: 800, height: 500)
        )
        tap.update([area])
        let done = DispatchSemaphore(value: 0)
        // Each press that waits for the main thread takes 50 ms, or 20 seconds
        // in all. The timeout leaves room for a busy machine to start the work.
        DispatchQueue.global().async {
            for _ in 0 ..< 400 {
                #expect(!tap.begin(at: CGPoint(x: 44, y: 200), flags: []))
            }
            done.signal()
        }
        #expect(done.wait(timeout: .now() + .seconds(10)) == .success)
    }

    @Test func finalIndexIncludesHiddenDesktops() throws {
        let order = try #require(DesktopOrder([display([41, 79, 48])]))
        #expect(order.moving(41, onto: 48)?.ids == [79, 48, 41])
        #expect(order.moving(48, onto: 41)?.ids == [48, 41, 79])
        #expect(order.moving(41, onto: 41) == nil)
        #expect(order.moving(99, onto: 41) == nil)
        #expect(order.moving(48, onto: 99) == nil)
    }

    @Test func refusesAmbiguousLayouts() {
        let valid = display([41, 48])
        #expect(DesktopOrder([valid, valid]) == nil)
        #expect(DesktopOrder([display([41, 41])]) == nil)
        #expect(DesktopOrder([display([41, 0])]) == nil)
        #expect(DesktopOrder([display([41, 48], active: 92)]) == nil)
        #expect(DesktopOrder([display([41, 48], type: 4)]) == nil)
        #expect(DesktopOrder([display([41, 48], type: 2)]) == nil)
        #expect(DesktopOrder([valid, display([48, 71], active: 71, name: "Side")], containing: 41) == nil)
        #expect(DesktopOrder([valid, display([56, 71], active: 71)], containing: 41) == nil)
    }

    @Test func dragStaysWithinItsDisplay() throws {
        let main = display([41, 48])
        let side = display([56, 63, 71], active: 63, name: "Side")
        let all = StatusBarLayout(slots: layout.slots + [
            StatusBarIconSlot(startX: 56, width: 23, label: "4", targetSpace: 4, spaceID: 56),
            StatusBarIconSlot(startX: 79, width: 17, label: "6", targetSpace: 6, spaceID: 71),
        ])
        let order = try #require(DesktopOrder([main, side], containing: 71))
        #expect(order.display == "Side")
        #expect(order.moving(71, onto: 41) == nil)
        #expect(order.moving(71, onto: 56)?.ids == [71, 56, 63])
        #expect(order != DesktopOrder([display([48, 41]), side], containing: 71))
        #expect(order != DesktopOrder([display([41, 48], active: 48), side], containing: 71))
        #expect(DesktopDrag(order: order, layout: all, start: 5, flags: []) == nil)
        #expect(DesktopDrag(order: order, layout: all, start: 50, flags: []) == nil)
        var drag = try #require(DesktopDrag(order: order, layout: all, start: 87, flags: []))
        let landed = drag.track(x: 5, inMenuBar: true)
        let target = try #require(landed)
        #expect(target.spaceID == 56)
        let slide = DesktopSlide(press: drag, target: target, x: 5, previous: nil, now: 0)
        #expect(slide.pointerOffset == -23)
        #expect(slide.slots.map(\.spaceID) == [56, 71])
        #expect(slide.offsets(at: 1) == [17, 0])
        let other = try #require(DesktopOrder([side, main], containing: 41))
        var right = try #require(DesktopDrag(order: other, layout: all, start: 10, flags: []))
        #expect(right.track(x: 93, inMenuBar: true)?.spaceID == 48)
    }

    @Test func dragThresholdAndCancelledDrop() throws {
        let order = try #require(DesktopOrder([display([41, 79, 48])]))
        for modifier: NSEvent.ModifierFlags in [.command, .control, .option, .shift] {
            #expect(DesktopDrag(order: order, layout: layout, start: 17, flags: modifier) == nil)
        }
        var press = try #require(DesktopDrag(order: order, layout: layout, start: 17, flags: []))
        #expect(press.track(x: 21, inMenuBar: true) == nil)
        #expect(!press.dragged)
        #expect(press.track(x: 26, inMenuBar: true)?.spaceID == 48)
        #expect(press.track(x: 26, inMenuBar: false) == nil)
        #expect(press.track(x: 17, inMenuBar: true) == nil)
        #expect(press.dragged)
    }

    @Test(arguments: [-1.0, 1.0])
    func thresholdAcrossSlotBoundary(direction: Double) throws {
        let order = try #require(DesktopOrder([display([41, 48])]))
        let start = 20 - direction
        var press = try #require(DesktopDrag(order: order, layout: layout, start: start, flags: []))
        #expect(press.track(x: start + direction * 5.99, inMenuBar: true) == nil)
        #expect(!press.dragged)
        #expect(press.track(x: start + direction * 6, inMenuBar: true) != nil)
        #expect(press.dragged)
    }

    @Test func horizontalOvershootAndVerticalCancellation() throws {
        let order = try #require(DesktopOrder([display([41, 79, 48])]))
        var right = try #require(DesktopDrag(order: order, layout: layout, start: 10, flags: []))
        var left = try #require(DesktopDrag(order: order, layout: layout, start: 32, flags: []))
        #expect(right.track(x: 120, inMenuBar: true)?.spaceID == 48)
        #expect(left.track(x: -120, inMenuBar: true)?.spaceID == 41)
        #expect(right.track(x: 120, inMenuBar: false) == nil)
        #expect(left.track(x: -120, inMenuBar: false) == nil)
        #expect(right.track(x: 120, inMenuBar: true)?.spaceID == 48)
        #expect(right.track(x: -120, inMenuBar: true) == nil)
    }

    @Test func driftingJustBelowTheMenuBarKeepsTheDrag() {
        let bounds = CGRect(x: 0, y: 0, width: 44, height: 24)
        for y in [0, 12, 24, -DesktopDrag.slack, 24 + DesktopDrag.slack] {
            #expect(DesktopDrag.isInMenuBar(y: y, bounds: bounds))
        }
        #expect(!DesktopDrag.isInMenuBar(y: -DesktopDrag.slack - 0.5, bounds: bounds))
        #expect(!DesktopDrag.isInMenuBar(y: -40, bounds: bounds))
    }

    @Test func everyFourDesktopMove() throws {
        let ids = [41, 48, 79, 82]
        let order = try #require(DesktopOrder([display(ids)]))
        for source in ids {
            for (index, target) in ids.enumerated() where source != target {
                let result = try #require(order.moving(source, onto: target))
                #expect(result.ids[index] == source)
                #expect(result.ids.filter { $0 != source } == ids.filter { $0 != source })
                #expect(result.active == order.active)
            }
        }
    }

    @Test func slideReversesFromCurrentPosition() throws {
        let order = try #require(DesktopOrder([display([41, 79, 48])]))
        let press = try #require(DesktopDrag(order: order, layout: layout, start: 10, flags: []))
        let slide = DesktopSlide(press: press, target: layout.slots.last, x: 43, previous: nil, now: 0)
        #expect(slide.targetID == 48)
        #expect(slide.pointerOffset == 24)
        #expect(slide.offsets(at: 0) == [0, 0])
        #expect(slide.offsets(at: 1) == [0, -20])
        let halfway = DesktopSlide.duration / 2
        let intermediate = slide.offsets(at: halfway)
        #expect(intermediate[1] > -20 && intermediate[1] < 0)
        let back = DesktopSlide(press: press, target: nil, x: 10, previous: slide, now: halfway)
        #expect(back.offsets(at: halfway) == intermediate)
        #expect(back.offsets(at: 1) == [0, 0])
        #expect(back.targetID == nil)
        let reverse = try #require(DesktopDrag(order: order, layout: layout, start: 32, flags: []))
        let left = DesktopSlide(press: reverse, target: layout.slots.first, x: 0, previous: nil, now: 0)
        #expect(left.targetID == 41)
        #expect(left.pointerOffset == -20)
        #expect(left.offsets(at: 1) == [24, 0])
    }

    @Test func ignoresPressOutsideVisibleIcons() throws {
        let order = try #require(DesktopOrder([display([41, 48])]))
        #expect(DesktopDrag(order: order, layout: layout, start: -1, flags: []) == nil)
        #expect(DesktopDrag(order: order, layout: layout, start: 45, flags: []) == nil)
        #expect(DesktopDrag(order: order, layout: .empty, start: 10, flags: []) == nil)
    }

    @Test func onlyOneMoveAfterFreshValidation() async throws {
        let stub = CGSStub()
        stub.displays = [display([41, 79, 48])]
        stub.activeDisplayIdentifier = "Main"
        let state = AppState(
            displaySpaceProvider: stub,
            skipObservers: true,
            store: DefaultsStore(suite: TestSuiteFactory.createSuite().suite)
        )
        let order = try #require(DesktopOrder(stub.displays))
        var press = try #require(DesktopDrag(order: order, layout: layout, start: 10, flags: []))
        _ = press.track(x: 32, inMenuBar: true)
        var calls = 0
        var reads = 0
        let controller = SpaceReorder(appState: state) { _ in
            reads += 1
            return DesktopOrder(stub.displays)
        } move: { source, displayID, index in
            calls += 1
            #expect(source == 41 && displayID == "Main" && index == 2)
            stub.displays = [display([79, 48, 41])]
            return true
        }
        state.spaceEditInProgress = true
        await controller.commit(press, onto: 48, interval: .zero)
        #expect(calls == 0)
        state.spaceEditInProgress = false
        await controller.commit(press, onto: 48, interval: .zero)
        #expect(calls == 1)
        #expect(reads == 3)
        #expect(!controller.disabled && !state.spaceEditInProgress)
        #expect(state.allSpaceEntries.map(\.id) == [79, 48, 41])
        await controller.commit(press, onto: 48, interval: .zero)
        #expect(calls == 1)
    }

    @Test func confirmationComparesOnlyTheOrder() throws {
        let expected = try #require(DesktopOrder([display([41, 79, 48])])?.moving(41, onto: 48))
        #expect(expected.isConfirmed(by: DesktopOrder([display([79, 48, 41])])))
        #expect(expected.isConfirmed(by: DesktopOrder([display([79, 48, 41], active: 79)])))
        #expect(expected.isConfirmed(by: DesktopOrder([display([79, 48, 41, 92])])))
        #expect(expected.isConfirmed(by: DesktopOrder([display([79, 41])])))
        #expect(!expected.isConfirmed(by: DesktopOrder([display([41, 79, 48])])))
        #expect(!expected.isConfirmed(by: DesktopOrder([display([79, 48, 41], name: "Side")])))
        #expect(!expected.isConfirmed(by: nil))
    }

    @Test func switchingSpaceWhileConfirmingKeepsDraggingOn() async throws {
        let stub = CGSStub()
        stub.displays = [display([41, 48])]
        stub.activeDisplayIdentifier = "Main"
        let state = AppState(
            displaySpaceProvider: stub,
            skipObservers: true,
            store: DefaultsStore(suite: TestSuiteFactory.createSuite().suite)
        )
        let order = try #require(DesktopOrder(stub.displays))
        var press = try #require(DesktopDrag(order: order, layout: layout, start: 10, flags: []))
        _ = press.track(x: 32, inMenuBar: true)
        let controller = SpaceReorder(appState: state, read: { _ in DesktopOrder(stub.displays) }) { _, _, _ in
            stub.displays = [display([48, 41], active: 48)]
            return true
        }
        await controller.commit(press, onto: 48, interval: .zero)
        #expect(!controller.disabled)
        #expect(!state.spaceEditInProgress)
    }

    @Test func unconfirmedMoveDisablesFurtherAttempts() async throws {
        let stub = CGSStub()
        stub.displays = [display([41, 48])]
        stub.activeDisplayIdentifier = "Main"
        let state = AppState(
            displaySpaceProvider: stub,
            skipObservers: true,
            store: DefaultsStore(suite: TestSuiteFactory.createSuite().suite)
        )
        let order = try #require(DesktopOrder(stub.displays))
        var press = try #require(DesktopDrag(order: order, layout: layout, start: 10, flags: []))
        _ = press.track(x: 32, inMenuBar: true)
        var calls = 0
        let controller = SpaceReorder(appState: state, read: { _ in order }) { _, _, _ in
            calls += 1
            return true
        }
        await controller.commit(press, onto: 48, interval: .zero)
        await controller.commit(press, onto: 48, interval: .zero)
        #expect(calls == 1)
        #expect(controller.disabled)
        #expect(!state.spaceEditInProgress)
    }
}
