import Foundation
@testable import RideCore
import Testing

struct DaylightTests {
    private let denver = Place(latitude: 39.75, longitude: -105)

    /// The times are from astropy, an astronomy library, for when the top of the sun is on the horizon.
    @Test("Right to a minute", arguments: [
        ("London at noon in June", Place(latitude: 51.5, longitude: -0.13), 1_782_045_000.0, true, 1_782_073_291.0),
        ("London at night in June", Place(latitude: 51.5, longitude: -0.13), 1_782_080_000, false, 1_782_099_802),
        ("Denver on a December afternoon", Place(latitude: 39.75, longitude: -105), 1_798_750_000, true, 1_798_760_720),
        // The sunset is already on the next day in London.
        ("Denver on a December evening", Place(latitude: 39.75, longitude: -105), 1_798_762_000, false, 1_798_813_267),
        ("Sydney in March", Place(latitude: -33.86, longitude: 151.2), 1_773_970_000, true, 1_773_994_018),
        ("Reykjavik in October", Place(latitude: 64.15, longitude: -21.94), 1_791_226_000, false, 1_791_273_070),
    ])
    func times(name: String, place: Place, now: Double, isLight: Bool, end: Double) throws {
        let daylight = try #require(Daylight(at: place, now: Date(timeIntervalSince1970: now)))
        #expect(daylight.isLight == isLight)
        #expect(abs(daylight.end.timeIntervalSince1970 - end) < 60)
    }

    @Test func itChangesAtSunset() throws {
        let day = try #require(Daylight(at: denver, now: Date(timeIntervalSince1970: 1_798_750_000)))
        let evening = try #require(Daylight(at: denver, now: day.end.addingTimeInterval(1)))
        #expect(day.isLight && !evening.isLight)
        #expect(evening.end > day.end)
    }

    @Test func farNorthTheSunStaysUpInJune() {
        #expect(Daylight(at: Place(latitude: 69.65, longitude: 18.96), now: Date(timeIntervalSince1970: 1_782_045_000)) == nil)
    }
}

struct KeptPlaceTests {
    private let here = Place(latitude: 40, longitude: -100)
    private let home = KeptPlace(name: "Lake House", at: Place(latitude: 40.01, longitude: -100))

    @Test func aPlaceYouAreAtIsNotOffered() {
        #expect(home.isAway(from: here))
        #expect(!home.isAway(from: Place(latitude: 40.009, longitude: -100)))
    }

    @Test func typingFindsAnyWordOfItsName() {
        #expect(home.matches("la") && home.matches("HOU") && home.matches("lake h") && home.matches(" lake "))
        #expect(!home.matches("ake") && !home.matches("lakes"))
    }

    @Test func itIsTheSameAfterSaving() throws {
        let saved = try JSONEncoder().encode([home])
        #expect(try JSONDecoder().decode([KeptPlace].self, from: saved) == [home])
    }

    @Test("Which way it is", arguments: [(0.01, 0.0, 0.0), (0, 0.01, 90), (-0.01, 0, 180), (0, -0.01, -90)])
    func way(north: Double, east: Double, degrees: Double) {
        let there = Place(latitude: here.latitude + north, longitude: here.longitude + east)
        #expect(abs(bearing(from: here, to: there) - degrees) < 0.001)
    }
}

struct RideAgainTests {
    private let route = [MapPoint(x: 0, y: 0), MapPoint(x: 0, y: 100), MapPoint(x: 100, y: 100)]

    @Test func itRidesTheSameWayAgain() throws {
        let ride = try #require(RideAgain(route))
        #expect(ride.meters == 200)
        #expect(ride.point(at: 0) == route[0] && ride.point(at: 100) == route[1])
        #expect(ride.point(at: 60) == MapPoint(x: 0, y: 60) && ride.point(at: 150) == MapPoint(x: 50, y: 100))
        #expect(ride.point(at: 200) == route[2] && ride.point(at: 999) == route[2])
        #expect(ride.heading(at: 0) == 0 && ride.heading(at: 50) == 0 && ride.heading(at: 200) == 90)
    }

    @Test func aRideThatNeverLeftIsNone() {
        #expect(RideAgain([]) == nil && RideAgain([route[0]]) == nil && RideAgain([route[0], route[0]]) == nil)
    }

    @Test func aThinnedLineKeepsItsEnds() {
        let line = [0.0, 1, 2, 7, 8, 20, 21].map { MapPoint(x: $0, y: 0) }
        #expect(thinned(line, apart: 6).map(\.x) == [0, 7, 21])
        #expect(thinned(Array(line.prefix(2)), apart: 6).map(\.x) == [0, 1])
        #expect(thinned([], apart: 6).isEmpty)
    }
}
