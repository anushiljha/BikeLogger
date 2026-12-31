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

    /// The new roads of the last ride.
    private func new(_ rides: [Place]...) -> NewRoads {
        NewRoads.find(in: rides.map { [$0] }).last!
    }

    @Test func theFirstRideIsAllNew() {
        let first = ride(from: (0, 0), to: (1000, 0)), new = new(first)
        #expect(abs(new.meters - 1000) < 1)
        #expect(new.stretches == [first])
    }

    @Test func theSameRoadAgainIsNot() {
        let first = ride(from: (0, 0), to: (1000, 0)), beside = ride(from: (1000, 8), to: (0, 8))
        #expect(new(first, beside) == NewRoads())
    }

    @Test func onlyThePartOnANewRoadCounts() throws {
        let first = ride(from: (0, 0), to: (1000, 0))
        let second = ride(from: (0, 0), to: (500, 0)) + ride(from: (500, 5), to: (500, 1000))
        let new = new(first, second), stretch = try #require(new.stretches.first)
        // The new road counts from where it leaves the old one's squares.
        #expect((950...1000).contains(new.meters))
        #expect(new.stretches.count == 1)
        #expect(stretch.last == second.last)
        #expect(stretch.allSatisfy { $0.longitude == second.last?.longitude })
    }

    @Test func aRoadOneBlockAwayIsNew() {
        let first = ride(from: (0, 0), to: (1000, 0)), next = ride(from: (0, 60), to: (1000, 60))
        #expect(abs(new(first, next).meters - 1000) < 1)
    }

    /// Only the first few meters after turning around, because the road just behind you doesn't
    /// count as ridden yet.
    @Test func ridingBackTheSameWayAddsAlmostNothing() {
        let there = ride(from: (0, 0), to: (1000, 0)), back = ride(from: (995, 0), to: (0, 0))
        #expect((1000...1060).contains(new(there + back).meters))
    }

    @Test func crossingAnOldRoadDoesNotCutANewOne() {
        let first = ride(from: (0, 0), to: (1000, 0)), across = ride(from: (500, -500), to: (500, 500))
        #expect(new(first, across).stretches == [across])
    }

    /// GPS can be off by more than a square for a moment.
    @Test func aShortWayOffAnOldRoadIsNotNew() {
        let first = ride(from: (0, 0), to: (1000, 0))
        let second = ride(from: (0, 0), to: (500, 0)) + ride(from: (505, 45), to: (540, 45)) + ride(from: (545, 0), to: (1000, 0))
        #expect(new(first, second) == NewRoads())
    }

    /// Nobody knows where you rode while nothing was recorded.
    @Test func whatWasNotRecordedIsNotNew() {
        let before = ride(from: (0, 0), to: (500, 0)), after = ride(from: (900, 0), to: (1500, 0))
        let new = NewRoads.find(in: [[before, after]])[0]
        #expect(new.stretches == [before, after])
        #expect(abs(new.meters - 1100) < 1)
    }

    @Test func aRideWithoutGPSChangesNothing() {
        let first = ride(from: (0, 0), to: (1000, 0))
        #expect(NewRoads.find(in: [[[]], [first], [[]], [first]]).map(\.stretches) == [[], [first], [], []])
        #expect(NewRoads.find(in: [[[]]]) == [NewRoads()])
    }
}
