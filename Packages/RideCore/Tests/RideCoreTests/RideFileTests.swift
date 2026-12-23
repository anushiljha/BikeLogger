import RideCore
import Testing

struct RideFileTests {
    @Test func aRideIsNamedAfterItsStartInUTC() {
        #expect(rideFileName(start: 1_799_172_902_000) == "BikeLogger-2027-01-05T181502Z.sqlite")
        #expect(rideFileName(start: 1_799_172_902_999) == "BikeLogger-2027-01-05T181502Z.sqlite")
    }
}
