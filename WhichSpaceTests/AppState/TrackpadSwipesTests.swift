import AppKit
import Testing
@testable import WhichSpace

@Suite("Trackpad swipes")
struct TrackpadSwipesTests {
    private typealias Verdict = TrackpadSwipe.Verdict

    /// Runs a swipe through its phases, as the trackpad would report it.
    private func verdicts(
        _ events: [(TrackpadSwipe.Phase, Double)], neighbors: TrackpadSwipe.Neighbors?
    ) -> [Verdict] {
        var swipe = TrackpadSwipe()
        return events.map { swipe.handle($0.0, at: 0, motion: $0.1) { neighbors } }
    }

    @Test("a swipe switches once, as soon as its direction is known")
    func switchesOnce() {
        let events: [(TrackpadSwipe.Phase, Double)] = [
            (.began, 0), (.changed, 0), (.changed, 0.01), (.changed, 0.6), (.changed, -0.2), (.ended, 0.5),
        ]
        #expect(verdicts(events, neighbors: [.left, .right]) == [
            .hold, .swallow, .turn(right: true), .swallow, .swallow, .finish,
        ])
    }

    @Test("a swipe left switches left")
    func switchesLeft() {
        #expect(verdicts([(.began, 0), (.changed, -0.01), (.ended, -1)], neighbors: .left) == [
            .hold, .turn(right: false), .finish,
        ])
    }

    @Test("a flick that only reports its speed still switches")
    func switchesOnRelease() {
        #expect(verdicts([(.began, 0), (.ended, 3)], neighbors: .right) == [.hold, .turnAndFinish(right: true)])
    }

    @Test("macOS gets the whole swipe where there is no Space to switch to")
    func bouncesAtTheEdge() {
        let events: [(TrackpadSwipe.Phase, Double)] = [
            (.began, 0), (.changed, 0.01), (.changed, 0.2), (.changed, -0.2), (.ended, 0),
        ]
        #expect(verdicts(events, neighbors: .left) == [.hold, .release, .pass, .pass, .pass])
    }

    @Test("macOS keeps swipes that are not for WhichSpace", arguments: [nil, TrackpadSwipe.Neighbors()])
    func leavesOthersAlone(neighbors: TrackpadSwipe.Neighbors?) {
        #expect(verdicts([(.began, 0), (.changed, 0.3), (.ended, 1)], neighbors: neighbors) == [.pass, .pass, .pass])
    }

    @Test("a swipe that goes nowhere is given back", arguments: [TrackpadSwipe.Phase.ended, .cancelled])
    func givesBackStillSwipe(last: TrackpadSwipe.Phase) {
        #expect(verdicts([(.began, 0), (last, 0)], neighbors: [.left, .right]) == [.hold, .release])
    }

    @Test("a swipe that lost its end does not affect the next one")
    func recoversFromMissingEnd() {
        let events: [(TrackpadSwipe.Phase, Double)] = [
            (.began, 0), (.changed, 0.1), (.began, 0), (.changed, -0.1), (.cancelled, 0), (.changed, 0.1),
        ]
        #expect(verdicts(events, neighbors: [.left, .right]) == [
            .hold, .turn(right: true), .hold, .turn(right: false), .finish, .pass,
        ])
    }

    /// A pinch or a rotation never begins a swipe, so only time can tell that
    /// the swipe is over.
    @Test("a swipe that lost its end lets go of later touches", arguments: [0, 0.1])
    func releasesTouches(motion: Double) {
        var swipe = TrackpadSwipe()
        #expect(!swipe.capturesTouches(at: 10))
        _ = swipe.handle(.began, at: 10, motion: 0) { .right }
        _ = swipe.handle(.changed, at: 10.2, motion: motion) { .right }
        #expect(swipe.capturesTouches(at: 10.3))
        #expect(!swipe.capturesTouches(at: 10.2 + TrackpadSwipe.captureTimeout))
    }

    @Test("the end of a swipe is still cleared when it comes late")
    func clearsLateEnd() {
        var swipe = TrackpadSwipe()
        _ = swipe.handle(.began, at: 10, motion: 0) { .right }
        _ = swipe.handle(.changed, at: 10, motion: 0.1) { .right }
        #expect(swipe.handle(.ended, at: 20, motion: 1) { .right } == .finish)
        #expect(!swipe.capturesTouches(at: 20))
    }

    @Test("neighbours are the Spaces either side", arguments: [
        (1, [1, 2, 3], .right), (2, [1, 2, 3], [.left, .right]), (3, [1, 2, 3], .left),
        (1, [1], []),
    ] as [(Int, [Int], TrackpadSwipe.Neighbors)])
    func neighbors(current: Int, spaces: [Int], expected: TrackpadSwipe.Neighbors) {
        #expect(SpaceSwitcher.swipeNeighbors(of: current, in: spaces) == expected)
    }

    @Test("an unknown Space has no neighbours")
    func unknownSpace() {
        #expect(SpaceSwitcher.swipeNeighbors(of: 9, in: [1, 2]) == nil)
    }

    @Test("clearing a swipe removes its motion from the fields and the payload", arguments: [true, false])
    func clearsMotion(hasPayload: Bool) throws {
        var events: [CGEvent] = []
        _ = SpaceSwitcher.postSwipeGesture(goRight: true, velocity: 2000, usesHIDPayload: hasPayload) {
            events.append($0)
        }
        let event = try #require(events.last)
        #expect(SpaceSwitcher.swipeReading(event)?.phase == .ended)
        #expect(SpaceSwitcher.swipeReading(event)?.motion != 0)

        let cleared = try #require(SpaceSwitcher.withoutMotion(event))
        let reading = try #require(SpaceSwitcher.swipeReading(cleared))
        #expect(reading.phase == .ended)
        #expect(reading.motion == 0)

        guard hasPayload else {
            return
        }
        // A 28-byte header, a 40-byte gesture that ends in the progress, then
        // a velocity that ends in three numbers
        let before = try payload(of: event)
        let after = try payload(of: cleared)
        #expect(before.subdata(in: 64 ..< 68) != Data(count: 4))
        #expect(after.subdata(in: 64 ..< 68) == Data(count: 4))
        #expect(before.subdata(in: 84 ..< 96) != Data(count: 12))
        #expect(after.subdata(in: 84 ..< 96) == Data(count: 12))
        #expect(after.subdata(in: 0 ..< 64) == before.subdata(in: 0 ..< 64))
        #expect(after.subdata(in: 68 ..< 84) == before.subdata(in: 68 ..< 84))
    }

    @Test("a payload that cannot be read is not passed off as still")
    func refusesUnknownPayload() throws {
        var events: [CGEvent] = []
        _ = SpaceSwitcher.postSwipeGesture(goRight: true, velocity: 2000, usesHIDPayload: true) { events.append($0) }
        var bytes = try #require(events.last?.data as Data?)
        let tag = try #require(bytes.range(of: Data([0, 96, 0x10, 0x6D])))
        var readable = bytes
        #expect(SpaceSwitcher.clearPayloadMotion(in: &readable))
        #expect(readable != bytes)

        // The type of the gesture inside, after the header and its own size
        bytes[tag.upperBound + 32] = 0xFF
        let unknown = bytes
        #expect(!SpaceSwitcher.clearPayloadMotion(in: &bytes))
        #expect(bytes == unknown)
    }

    /// The 96-byte HID payload, which follows its size and field number.
    private func payload(of event: CGEvent) throws -> Data {
        let bytes = try #require(event.data as Data?)
        let tag = try #require(bytes.range(of: Data([0, 96, 0x10, 0x6D])))
        return Data(bytes[tag.upperBound...].prefix(96))
    }
}
