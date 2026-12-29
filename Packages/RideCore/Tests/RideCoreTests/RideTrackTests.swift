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
}
