import RideCore
import Testing

struct NewRoadsTests {
    /// A straight ride with a place every 5 m, from meters east and north.
    private func ride(from a: (Double, Double), to b: (Double, Double)) -> [Place] {
        let length = max(abs(b.0 - a.0), abs(b.1 - a.1)), steps = Int(length / 5)
        return (0...steps).map { step in
            let part = Double(step) / Double(steps)
            // On the equator a degree is as long both ways.
            return Place(
                latitude: (a.1 + (b.1 - a.1) * part) / 111_320, longitude: (a.0 + (b.0 - a.0) * part) / 111_320
            )
        }
    }

    @Test func theFirstRideIsAllNew() {
        let first = ride(from: (0, 0), to: (1000, 0))
        #expect(abs(metersOnNewRoads([first], from: 0) - 1000) < 1)
    }

    @Test func theSameRoadAgainIsNot() {
        let first = ride(from: (0, 0), to: (1000, 0)), beside = ride(from: (1000, 8), to: (0, 8))
        #expect(metersOnNewRoads([first, beside], from: 1) == 0)
        #expect(abs(metersOnNewRoads([first, beside], from: 0) - 1000) < 1)
    }

    @Test func onlyThePartOnANewRoadCounts() {
        let first = ride(from: (0, 0), to: (1000, 0))
        let second = ride(from: (0, 0), to: (500, 0)) + ride(from: (500, 5), to: (500, 1000))
        // The new road counts from where it leaves the old one's squares.
        #expect((950...1000).contains(metersOnNewRoads([first, second], from: 1)))
    }

    @Test func aRoadOneBlockAwayIsNew() {
        let first = ride(from: (0, 0), to: (1000, 0)), next = ride(from: (0, 60), to: (1000, 60))
        #expect(abs(metersOnNewRoads([first, next], from: 1) - 1000) < 1)
    }

    /// Only the first few meters after turning around, because the road just behind you doesn't
    /// count as ridden yet.
    @Test func ridingBackTheSameWayAddsAlmostNothing() {
        let there = ride(from: (0, 0), to: (1000, 0)), back = ride(from: (995, 0), to: (0, 0))
        #expect((1000...1060).contains(metersOnNewRoads([there + back], from: 0)))
    }

    @Test func aRideWithoutGPSChangesNothing() {
        let first = ride(from: (0, 0), to: (1000, 0))
        #expect(metersOnNewRoads([[], first, []], from: 2) == 0)
        #expect(metersOnNewRoads([[]], from: 0) == 0)
    }
}
