import CoreGraphics
import Foundation
import Testing
@testable import WhichSpace

struct SpaceCloserTests {
    private static func display(
        _ displayID: String = "Main",
        spaces: [(id: Int, isFullscreen: Bool)],
        activeSpaceID: Int
    ) -> NSDictionary {
        CGSStub.makeDisplay(displayID: displayID, spaces: spaces, activeSpaceID: activeSpaceID)
    }

    /// A display whose second entry is a system Space, which Mission Control
    /// leaves out of its Spaces bar.
    private static func displayWithSystemSpace() -> NSDictionary {
        let spaces: [[String: Any]] = [
            ["ManagedSpaceID": 10],
            ["ManagedSpaceID": 11, "type": 2],
            ["ManagedSpaceID": 12],
            ["ManagedSpaceID": 13],
        ]
        return [
            "Display Identifier": "Main",
            "Spaces": spaces,
            "Current Space": ["ManagedSpaceID": 10],
        ] as NSDictionary
    }

    // MARK: - Target

    @Test("an inactive Desktop resolves to its position in the Spaces bar")
    func inactiveDesktopResolves() {
        let displays = [
            Self.display(spaces: [(10, false), (11, false), (12, true), (13, false)], activeSpaceID: 10),
        ]

        let result = SpaceCloser.target(for: 13, in: displays)

        #expect(result == .success(SpaceCloser.Target(
            spaceID: 13,
            displayID: "Main",
            index: 3,
            thumbnailCount: 4,
            displayCount: 1
        )))
    }

    @Test("system Spaces are left out of the position and the thumbnail count")
    func systemSpacesAreSkipped() {
        let result = SpaceCloser.target(for: 13, in: [Self.displayWithSystemSpace()])

        #expect(result == .success(SpaceCloser.Target(
            spaceID: 13,
            displayID: "Main",
            index: 2,
            thumbnailCount: 3,
            displayCount: 1
        )))
    }

    @Test("the position counts from the start of the Space's own display")
    func positionIsPerDisplay() {
        let displays = [
            Self.display("DisplayA", spaces: [(10, false), (11, false)], activeSpaceID: 10),
            Self.display("DisplayB", spaces: [(20, false), (21, false), (22, false)], activeSpaceID: 20),
        ]

        let result = SpaceCloser.target(for: 22, in: displays)

        #expect(result == .success(SpaceCloser.Target(
            spaceID: 22,
            displayID: "DisplayB",
            index: 2,
            thumbnailCount: 3,
            displayCount: 2
        )))
    }

    @Test("the active Space is refused")
    func activeSpaceIsRefused() {
        let displays = [Self.display(spaces: [(10, false), (11, false)], activeSpaceID: 11)]

        #expect(SpaceCloser.target(for: 11, in: displays) == .failure(.current))
    }

    @Test("a fullscreen app's Space is refused")
    func fullscreenSpaceIsRefused() {
        let displays = [Self.display(spaces: [(10, false), (11, false), (12, true)], activeSpaceID: 10)]

        #expect(SpaceCloser.target(for: 12, in: displays) == .failure(.fullscreen))
    }

    @Test("the only Desktop on a display is refused even beside fullscreen Spaces")
    func lastDesktopIsRefused() {
        let displays = [
            Self.display("DisplayA", spaces: [(10, false), (11, false)], activeSpaceID: 10),
            Self.display("DisplayB", spaces: [(20, true), (21, false)], activeSpaceID: 20),
        ]

        #expect(SpaceCloser.target(for: 21, in: displays) == .failure(.lastDesktop))
    }

    @Test("a display without a known active Space refuses, since it could be the active one")
    func unknownActiveSpaceIsRefused() {
        let spaces: [[String: Any]] = [["ManagedSpaceID": 10], ["ManagedSpaceID": 11]]
        let display = ["Display Identifier": "Main", "Spaces": spaces] as NSDictionary

        #expect(SpaceCloser.target(for: 11, in: [display]) == .failure(.current))
    }

    @Test("a Space CGS no longer lists is not found")
    func missingSpaceIsNotFound() {
        let displays = [Self.display(spaces: [(10, false), (11, false)], activeSpaceID: 10)]

        #expect(SpaceCloser.target(for: 99, in: displays) == .failure(.notFound))
        #expect(SpaceCloser.target(for: 10, in: []) == .failure(.notFound))
    }

    // MARK: - Confirmation

    @Test("closing asks only with confirmation on and windows present or unknown")
    func confirmationFollowsTheSetting() {
        #expect(SpaceCloser.needsConfirmation(.known([12]), enabled: true))
        #expect(SpaceCloser.needsConfirmation(.unknown, enabled: true))
        #expect(!SpaceCloser.needsConfirmation(.known([]), enabled: true))
        #expect(!SpaceCloser.needsConfirmation(.known([12]), enabled: false))
        #expect(!SpaceCloser.needsConfirmation(.unknown, enabled: false))
    }

    // MARK: - Thumbnail

    private static let target = SpaceCloser.Target(
        spaceID: 12,
        displayID: "Main",
        index: 1,
        thumbnailCount: 3,
        displayCount: 1
    )

    @Test("the thumbnail at the target's position is chosen")
    func thumbnailAtPosition() {
        let thumbnail = SpaceCloser.thumbnail(for: Self.target, in: ["a", "b", "c"]) { _ in true }

        #expect(thumbnail == "b")
    }

    @Test("a bar holding a different number of Spaces is not trusted")
    func countMismatchIsRejected() {
        #expect(SpaceCloser.thumbnail(for: Self.target, in: ["a", "b"]) { _ in true } == nil)
        #expect(SpaceCloser.thumbnail(for: Self.target, in: ["a", "b", "c", "d"]) { _ in true } == nil)
    }

    @Test("a thumbnail without the remove action is not used")
    func thumbnailWithoutRemoveActionIsRejected() {
        let thumbnail = SpaceCloser.thumbnail(for: Self.target, in: ["a", "b", "c"]) { $0 != "b" }

        #expect(thumbnail == nil)
    }

    // MARK: - Display Group

    @Test("with one display its lone group is used whatever display it reports")
    func loneGroupIsUsedForOneDisplay() {
        let group = SpaceCloser.displayGroup(for: nil, in: [7 as CGDirectDisplayID], displayCount: 1) { $0 }

        #expect(group == 7)
    }

    @Test("with several displays a lone group must report the target's display")
    func loneGroupMustMatchWithSeveralDisplays() {
        let groups: [CGDirectDisplayID] = [7]

        #expect(SpaceCloser.displayGroup(for: 8, in: groups, displayCount: 2) { $0 } == nil)
        #expect(SpaceCloser.displayGroup(for: 7, in: groups, displayCount: 2) { $0 } == 7)
    }

    @Test("with several display groups the one for the target's display is chosen")
    func groupMatchesDisplay() {
        let groups: [CGDirectDisplayID] = [1, 2, 3]

        #expect(SpaceCloser.displayGroup(for: 2, in: groups, displayCount: 3) { $0 } == 2)
        #expect(SpaceCloser.displayGroup(for: 9, in: groups, displayCount: 3) { $0 } == nil)
        #expect(SpaceCloser.displayGroup(for: nil, in: groups, displayCount: 3) { $0 } == nil)
    }
}
