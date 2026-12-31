import RideCore
import Testing

struct RideTrackTests {
    /// 100 m farther north each time.
    private func place(_ steps: Double) -> Place {
        Place(latitude: 10 + steps * 100 / 111_320, longitude: 20)
    }

    @Test func ridingAddsUp() {
        var track = RideTrack()
        for step in 0...10 {
            track.add(time: step * 10_000, place: place(Double(step)), speed: 10, course: 0)
        }
        #expect(abs(track.meters - 1000) < 1)
        #expect(track.route.count == 11)
        #expect(track.here == place(10))
    }

    @Test func aParkedPhoneGoesNowhere() {
        var track = RideTrack()
        for second in 0...600 {
            track.add(time: second * 1000, place: place(second % 2 == 0 ? 0 : 0.1), speed: 0.4, course: nil)
        }
        #expect(track.meters == 0)
        #expect(track.route.count == 1)
    }

    @Test func aBreakInTheFixesCountsAsAStraightLine() {
        var track = RideTrack()
        track.add(time: 0, place: place(0), speed: nil, course: nil)
        track.add(time: 60_000, place: place(3), speed: nil, course: nil)
        #expect(abs(track.meters - 300) < 1)
    }

    @Test func theHeadingStaysWhileStopped() {
        var track = RideTrack()
        #expect(track.heading == nil)
        track.add(time: 0, place: place(0), speed: 5, course: 90)
        track.add(time: 1000, place: place(0), speed: 0, course: 270)
        track.add(time: 2000, place: place(0), speed: nil, course: nil)
        #expect(track.heading == 90)
    }

    @Test func anOldFixIsLeftOut() {
        var track = RideTrack()
        track.add(time: 5000, place: place(1), speed: 5, course: 0)
        track.add(time: 4000, place: place(0), speed: 5, course: 0)
        #expect(track.meters == 0)
        #expect(track.here == place(1))
    }

    @Test func waitingAndBreaksDoNotSlowTheAverage() throws {
        var track = RideTrack()
        #expect(track.movingSpeed == nil)
        // 10 m each second, a minute at a light, 10 m each second, and a minute without fixes.
        for second in 0...10 { track.add(time: second * 1000, place: place(Double(second) / 10), speed: 10, course: 0) }
        for second in 11...70 { track.add(time: second * 1000, place: place(1), speed: 0, course: nil) }
        for second in 71...80 { track.add(time: second * 1000, place: place(Double(second - 60) / 10), speed: 10, course: 0) }
        track.add(time: 140_000, place: place(3), speed: 10, course: 0)
        #expect(abs(track.meters - 300) < 1)
        // The first second after each stop counts as moving, although you hadn't moved yet.
        #expect(try abs(#require(track.movingSpeed) - 200.0 / 21) < 0.1)
    }

    @Test func aQuarterMileMakesARide() {
        var track = RideTrack()
        for step in 0...4 { track.add(time: step * 1000, place: place(Double(step)), speed: 10, course: 0) }
        #expect(!track.isRealRide)
        track.add(time: 5000, place: place(5), speed: 10, course: 0)
        #expect(track.isRealRide)
    }
}

/// Where the way is cut for the seconds that are missing.
struct RouteGapTests {
    /// A place every second, 10 m apart.
    private let track: RideTrack = {
        var track = RideTrack()
        for second in 0...10 { track.add(time: second * 1000, place: RouteGapTests.place(second), speed: 10, course: 0) }
        return track
    }()

    private static func place(_ second: Int) -> Place {
        Place(latitude: 10 + Double(second) * 10 / 111_320, longitude: 20)
    }

    private func places(_ seconds: ClosedRange<Int>) -> [Place] { seconds.map(Self.place) }

    @Test func aWholeRideIsOnePiece() {
        let (ridden, missing) = track.split(at: [])
        #expect(ridden == [track.route])
        #expect(missing.isEmpty)
    }

    @Test func aGapCutsTheRoute() {
        let (ridden, missing) = track.split(at: [Gap(start: 3500, end: 5200)])
        #expect(ridden == [places(0...3), places(6...10)])
        #expect(missing.count == 1)
        #expect(missing.first?.from == Self.place(3))
        #expect(missing.first?.to == Self.place(6))
        #expect(missing.first?.length == 1700)
    }

    @Test func gapsWithNoPlaceBetweenThemAreOne() {
        let (ridden, missing) = track.split(at: [Gap(start: 2100, end: 3500), Gap(start: 3700, end: 5000)])
        #expect(ridden == [places(0...2), places(5...10)])
        #expect(missing.map(\.length) == [2700])
        #expect(missing.first?.to == Self.place(5))
    }

    @Test func gapsAtTheEndsAreNotOnTheWay() {
        let (ridden, missing) = track.split(at: [Gap(start: -5000, end: 0), Gap(start: 10_500, end: 60_000)])
        #expect(ridden == [track.route])
        #expect(missing.isEmpty)
    }

    @Test func aRideWithoutGPSHasNoRoute() {
        let (ridden, missing) = RideTrack().split(at: [Gap(start: 0, end: 5000)])
        #expect(ridden == [[]])
        #expect(missing.isEmpty)
    }
}
