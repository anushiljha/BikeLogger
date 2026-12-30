import RideCore
import Testing

struct StopDetectorTests {
    /// A ride with one fix a second.
    private struct TestRide {
        var detector = StopDetector()
        var second = 0

        var state: StopDetector.State { detector.state }

        mutating func go(_ speed: Double?, seconds: Int) {
            for _ in 0..<seconds {
                second += 1
                detector.add(time: second * 1000, speed: speed)
            }
        }
    }

    @Test func aForgottenRidePausesAndThenEnds() {
        var ride = TestRide()
        ride.go(5, seconds: 60)
        ride.go(0, seconds: 119)
        #expect(ride.state == .going)
        ride.go(0, seconds: 1)
        #expect(ride.state == .paused)
        ride.go(0, seconds: 59)
        #expect(ride.state == .paused)
        ride.go(0, seconds: 1)
        #expect(ride.state == .ended)
    }

    @Test func aPauseKnowsWhenTheRideEnds() {
        var ride = TestRide()
        ride.go(0, seconds: 30)
        #expect(ride.detector.end == nil)
        ride.go(5, seconds: 60)
        ride.go(0, seconds: 130)
        // The last riding was at 90 seconds.
        #expect(ride.detector.end == 270_000)
    }

    @Test func gettingReadyDoesNotCount() {
        var ride = TestRide()
        ride.go(0, seconds: 600)
        #expect(ride.state == .going)
    }

    @Test func ridingAgainCancelsThePause() {
        var ride = TestRide()
        ride.go(5, seconds: 60)
        ride.go(0, seconds: 150)
        ride.go(5, seconds: 9)
        #expect(ride.state == .paused)
        ride.go(5, seconds: 1)
        #expect(ride.state == .going)
        // And the 2 minutes start over.
        ride.go(0, seconds: 119)
        #expect(ride.state == .going)
        ride.go(0, seconds: 1)
        #expect(ride.state == .paused)
    }

    /// The app stops the ride at the end. If it can't save it, the ride has to carry on.
    @Test func ridingAgainCancelsTheEndToo() {
        var ride = TestRide()
        ride.go(5, seconds: 60)
        ride.go(0, seconds: 200)
        #expect(ride.state == .ended)
        ride.go(5, seconds: 10)
        #expect(ride.state == .going)
    }

    @Test("Walking, one wrong speed or no speed isn't riding")
    func notRiding() {
        var ride = TestRide()
        ride.go(5, seconds: 60)
        ride.go(1.5, seconds: 60)
        ride.go(20, seconds: 1)
        ride.go(nil, seconds: 118)
        #expect(ride.state == .paused)
        ride.go(nil, seconds: 1)
        #expect(ride.state == .ended)
    }

    @Test func losingGPSStartsTheCountAgain() {
        var ride = TestRide()
        ride.go(5, seconds: 60)
        ride.go(0, seconds: 100)
        // A tunnel, with no fix for 5 minutes.
        ride.second += 300
        ride.go(0, seconds: 1)
        #expect(ride.state == .going)
        ride.go(0, seconds: 119)
        #expect(ride.state == .going)
        ride.go(0, seconds: 1)
        #expect(ride.state == .paused)
    }

    @Test func losingGPSBeforeSettingOffStartsNothing() {
        var ride = TestRide()
        ride.go(0, seconds: 10)
        ride.second += 60
        ride.go(0, seconds: 600)
        #expect(ride.state == .going)
    }
}
