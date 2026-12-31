import Foundation
@testable import RideCore
import Testing

struct RideCameraTests {
    private let here = MapPoint(x: 750, y: 750)

    private func isClose(_ a: RideCamera.Point, _ b: RideCamera.Point) -> Bool {
        hypot(a.x - b.x, a.y - b.y) < 0.001
    }

    private func sign(_ kind: UInt8 = 0, heading: UInt8) -> MapSquare.Sign {
        // In the square from 500 to 1000 m, at 750, 750.
        MapSquare(id: 1001, lines: [], signs: [kind, heading, 232, 3, 232, 3]).signs[0]
    }

    @Test("You always ride up", arguments: [
        (0.0, MapPoint(x: 750, y: 850)), (90, MapPoint(x: 850, y: 750)),
        (180, MapPoint(x: 750, y: 650)), (630, MapPoint(x: 650, y: 750)),
    ] as [(Double, MapPoint)])
    func aheadIsUp(heading: Double, ahead: MapPoint) {
        let camera = RideCamera(here: here, heading: heading, zoom: 0, route: [])
        #expect(isClose(camera.point(here), RideCamera.you))
        #expect(isClose(camera.point(ahead), .init(x: 201, y: 270)))
    }

    @Test("The whole route fits, whichever way it's turned", arguments: 0..<12)
    func wholeRoute(twelfth: Int) {
        let route = [MapPoint(x: 0, y: 0), MapPoint(x: 3000, y: 200), MapPoint(x: 2000, y: 4000)]
        let camera = RideCamera(here: here, heading: Double(twelfth) * 30, zoom: 1, route: route)
        for place in route + [here] {
            let point = camera.point(place)
            #expect(hypot(point.x - RideCamera.routeMiddle.x, point.y - RideCamera.routeMiddle.y) <= 176.001)
        }
    }

    @Test func aShortRouteIsNotBlownUp() {
        let route = [MapPoint(x: 740, y: 750)]
        #expect(RideCamera(here: here, heading: 0, zoom: 1, route: route).scale == RideCamera.pointsPerMeter)
        // Before the first few meters there is only one place.
        let start = RideCamera(here: here, heading: 0, zoom: 1, route: [])
        #expect(isClose(start.point(here), RideCamera.routeMiddle))
    }

    @Test func zoomingOutMovesYouInAStraightLine() {
        let route = [MapPoint(x: 0, y: 0), MapPoint(x: 3000, y: 200)]
        var camera = RideCamera(here: here, heading: 40, zoom: 0, route: route)
        let start = camera.point(here)
        camera.zoom = 1
        let end = camera.point(here)
        for zoom in [0.2, 0.5, 0.8] {
            camera.zoom = zoom
            let point = camera.point(here)
            #expect((min(start.x, end.x)...max(start.x, end.x)).contains(point.x))
            #expect((min(start.y, end.y)...max(start.y, end.y)).contains(point.y))
        }
    }

    @Test func signsStandOnTheRightOfTheirRoad() {
        let camera = RideCamera(here: here, heading: 90, zoom: 0, route: [])
        #expect(isClose(camera.point(beside: sign(heading: 45)), .init(x: 231, y: 470)))
        // For someone who comes from the right, that's above the road.
        #expect(isClose(camera.point(beside: sign(heading: 0)), .init(x: 201, y: 440)))
        #expect(isClose(camera.point(beside: sign(1, heading: 255)), .init(x: 231, y: 470)))
    }

    @Test func theMapTurnsTheShortWay() {
        func turn(from old: Double, to new: Double) -> Double {
            RideCamera(here: here, heading: old, zoom: 0, route: []).heading(turnedTo: new)
        }
        #expect(turn(from: 350, to: 10) == 370)
        #expect(turn(from: 370, to: 350) == 350)
        #expect(turn(from: 90, to: 180) == 180)
    }
}
