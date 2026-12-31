import RideCore
import Testing

struct MapFitTests {
    @Test func theWiderSideFillsTheBox() throws {
        let places = [MapPoint(x: 1000, y: 500), MapPoint(x: 3000, y: 1500)]
        let fit = try #require(MapFit(places, width: 220, height: 300, margin: 10))
        #expect(fit.scale == 0.1)
        // North is up, so the place with the larger y is higher on the screen.
        #expect(fit.point(places[0]) == .init(x: 10, y: 200))
        #expect(fit.point(places[1]) == .init(x: 210, y: 100))
    }

    @Test func aShortRideStaysSmall() throws {
        let fit = try #require(MapFit([MapPoint(x: 0, y: 0), MapPoint(x: 10, y: 0)], width: 400, height: 400))
        #expect(fit.scale == 2)
    }

    @Test func withoutPlacesThereIsNothingToFit() {
        #expect(MapFit([], width: 100, height: 100) == nil)
    }

    /// The screen's first layout can be this small.
    @Test func aBoxSmallerThanItsMarginsDoesNotFlipTheMap() throws {
        let fit = try #require(MapFit([MapPoint(x: 0, y: 0), MapPoint(x: 10, y: 0)], width: 0, height: 0, margin: 26))
        #expect(fit.scale == 0)
    }

    @Test func placesTooCloseToSeeAreLeftOut() throws {
        let places = (0...1000).map { MapPoint(x: Double($0), y: 0) }
        let fit = try #require(MapFit(places, width: 100, height: 100))
        let line = fit.line(places)
        #expect((50...70).contains(line.count))
        #expect(line.first == fit.point(places[0]))
        #expect(line.last == fit.point(places[1000]))
        // Farther apart for a wide line, whose end would be crooked otherwise.
        let wide = fit.line(places, apart: 30)
        #expect(wide == [0, 300, 600, 1000].map { fit.point(places[$0]) })
    }
}
