import RideCore
import Testing

@Test("A phone lying face up reads +9.81 on z")
func faceUp() {
    #expect(abs(metersPerSecondSquared(fromG: -1) - 9.81) < 0.01)
}

@Test("Sea-level pressure in hPa")
func seaLevel() {
    #expect(abs(hectopascals(fromKilopascals: 101.325) - 1013.25) < 0.001)
}

@Test("A mile in four minutes is 15 mph")
func fourMinuteMile() {
    #expect(abs(milesPerHour(fromMetersPerSecond: 1609.344 / 240) - 15) < 0.001)
}
