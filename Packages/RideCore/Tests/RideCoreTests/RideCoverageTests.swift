import RideCore
import Testing

@Test("A steady ride has no gaps")
func steadyRide() {
    let ride = RideCoverage(start: 0, end: 3000, readings: [0, 1000, 2000, 3000])
    #expect(ride.gaps.isEmpty)
    #expect(ride.recorded == 3000)
    #expect(ride.longestGap == 0)
}

@Test("A gap is more than one second", arguments: [(1000, 0), (1001, 1)])
func gapLimit(silence: Int, gaps: Int) {
    let ride = RideCoverage(start: 0, end: silence, readings: [0, silence])
    #expect(ride.gaps.count == gaps)
}

@Test("Gaps add up to the time lost")
func severalGaps() {
    let ride = RideCoverage(start: 0, end: 10_000, readings: [0, 500, 3000, 3500, 9000, 10_000])
    #expect(ride.gaps == [Gap(start: 500, end: 3000), Gap(start: 3500, end: 9000)])
    #expect(ride.lost == 8000)
    #expect(ride.recorded == 2000)
    #expect(ride.longestGap == 5500)
}

@Test("A recorder that starts late or dies early leaves a gap")
func missingEnds() {
    let ride = RideCoverage(start: 0, end: 60_000, readings: [5000, 5500, 6000])
    #expect(ride.gaps == [Gap(start: 0, end: 5000), Gap(start: 6000, end: 60_000)])
    #expect(ride.recorded == 1000)
}

@Test("A ride with no readings is all gap")
func noReadings() {
    let ride = RideCoverage(start: 0, end: 60_000, readings: [])
    #expect(ride.recorded == 0)
    #expect(ride.longestGap == 60_000)
}

@Test("Adding readings as they come gives the same answer as all at once")
func growingRide() {
    let readings = [0, 500, 3000, 3500, 9000]
    var ride = RideCoverage(start: 0, end: 0, readings: [])
    for time in readings {
        ride.advance(to: time)
    }
    ride.advance(to: 10_500)
    #expect(ride == RideCoverage(start: 0, end: 10_500, readings: readings))
}

@Test("A ride's saved gaps give the same answer as its readings")
func savedGaps() {
    let ride = RideCoverage(start: 0, end: 10_000, readings: [0, 500, 3000, 3500, 9000])
    #expect(RideCoverage(start: 0, end: 10_000, gaps: ride.gaps) == ride)
}
