import Foundation
@testable import RideCore
import Testing

struct HomeCameraTests {
    private let here = MapPoint(x: 750, y: 750)

    private func camera(scale: Double = 0.5, heading: Double = 0) -> HomeCamera {
        HomeCamera(middle: here, spot: .init(x: 200, y: 400), scale: scale, heading: heading)
    }

    private func isClose(_ a: HomeCamera.Point, _ b: HomeCamera.Point) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }
    private func isClose(_ a: MapPoint, _ b: MapPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.001 }

    @Test("The way you face is up", arguments: [
        (0.0, MapPoint(x: 750, y: 850)), (90, MapPoint(x: 850, y: 750)),
        (180, MapPoint(x: 750, y: 650)), (630, MapPoint(x: 650, y: 750)),
    ] as [(Double, MapPoint)])
    func aheadIsUp(heading: Double, ahead: MapPoint) {
        #expect(isClose(camera(heading: heading).point(here), .init(x: 200, y: 400)))
        #expect(isClose(camera(heading: heading).point(ahead), .init(x: 200, y: 350)))
    }

    @Test("A finger finds the place under it", arguments: [0.0, 37, 200, -80])
    func placeUnderAFinger(heading: Double) {
        let camera = camera(heading: heading), place = MapPoint(x: 1234, y: -56)
        #expect(isClose(camera.place(at: camera.point(place)), place))
    }

    @Test("A dragged map stays under the finger", arguments: [0.0, 37, 200, -80])
    func dragging(heading: Double) {
        let camera = camera(heading: heading), place = MapPoint(x: 800, y: 900)
        let before = camera.point(place), after = camera.dragged(x: 30, y: -70).point(place)
        #expect(isClose(after, .init(x: before.x + 30, y: before.y - 70)))
    }

    @Test("A pinched map stays under the fingers", arguments: [0.0, 37, 200, -80])
    func pinching(heading: Double) {
        let camera = camera(heading: heading), fingers = HomeCamera.Point(x: 90, y: 610)
        let after = camera.zoomed(by: 2, around: fingers, within: 0.03...1.5)
        #expect(after.scale == 1)
        #expect(after.spot == camera.spot)
        #expect(isClose(after.point(camera.place(at: fingers)), fingers))
        // Around your dot, only the scale changes.
        #expect(isClose(camera.zoomed(by: 0.4, around: camera.spot, within: 0.03...1.5).middle, here))
    }

    @Test func aPinchStopsAtTheEnds() {
        let around = HomeCamera.Point(x: 90, y: 610), scales = 0.03...1.5
        #expect(camera().zoomed(by: 100, around: around, within: scales).scale == 1.5)
        #expect(camera().zoomed(by: 0.001, around: around, within: scales).scale == 0.03)
        // All your roads can need a map that is farther away than that.
        #expect(camera(scale: 0.01).zoomed(by: 0.9, around: around, within: scales).scale == 0.01)
        #expect(camera(scale: 0.01).zoomed(by: 2, around: around, within: scales).scale == 0.02)
    }

    @Test func aMoveStartsAndEndsWhereItShould() {
        let far = HomeCamera(middle: MapPoint(x: 5000, y: 100), spot: .init(x: 200, y: 440), scale: 0.1, heading: 90)
        let move = CameraMove(from: camera(), to: far, start: 100, length: 0.6)
        // SwiftUI can ask for a moment just before it began.
        #expect(move.camera(at: 99.9) == camera())
        #expect(move.camera(at: 100) == camera())
        #expect(move.camera(at: 100.6) == far)
        #expect(move.camera(at: .infinity) == far)
        #expect(CameraMove(far).camera(at: 0) == far)
    }

    @Test func zoomingMovesAPlaceInAStraightLine() {
        let far = HomeCamera(middle: MapPoint(x: 5000, y: 100), spot: .init(x: 200, y: 400), scale: 0.05)
        let place = MapPoint(x: 900, y: 300), a = camera().point(place), b = far.point(place)
        for part in [0.1, 0.4, 0.7, 0.95] {
            let point = camera().moved(to: far, part: part).point(place)
            let off = (point.x - a.x) * (b.y - a.y) - (point.y - a.y) * (b.x - a.x)
            #expect(abs(off) / hypot(b.x - a.x, b.y - a.y) < 0.001)
        }
    }

    @Test func theMapTurnsTheShortWay() {
        #expect(turned(from: 350, to: 10) == 370)
        #expect(turned(from: 370, to: 350) == 350)
        #expect(turned(from: -170, to: 170) == -190)
        let halfway = camera(heading: 350).moved(to: camera(heading: 10), part: 0.5)
        #expect(halfway.heading == 360)
    }

    @Test func turningThePhoneGoesOnFromWhereTheMapIs() {
        var move = CameraMove(camera(heading: 10))
        move.turn(to: 20, at: 50)
        let halfway = move.camera(at: 50.1).heading
        #expect(halfway > 10 && halfway < 20)
        // The next reading comes before that is done, and the map doesn't jump.
        move.turn(to: 30, at: 50.1)
        #expect(abs(move.camera(at: 50.1).heading - halfway) < 0.001)
        #expect(move.camera(at: 50.3).heading == 30)
    }

    @Test func turningThePhoneDoesNotCutAZoomShort() {
        var move = CameraMove(from: camera(heading: 350), to: camera(scale: 0.1, heading: 350), start: 0, length: 0.6)
        move.turn(to: 5, at: 0.1)
        #expect(move.end == 0.6)
        #expect(move.to.scale == 0.1 && move.to.heading == 365)
    }
}

struct ArrowFlightTests {
    private let sign = ArrowPose(point: .init(x: 136, y: 737), turn: 0, size: 1.35)
    private let you = ArrowPose(point: .init(x: 201, y: 470), turn: 350, size: 1.55)

    @Test func itLeavesTheSignAndLandsOnYou() {
        let flight = ArrowFlight(from: sign, start: 10, length: 0.7)
        #expect(flight.pose(at: 9.9, to: you) == sign)
        #expect(flight.pose(at: 10.7, to: you) == you)
        #expect(flight.pose(at: .infinity, to: you) == you)
        let almost = flight.pose(at: 10.699, to: you)
        #expect(hypot(almost.point.x - 201, almost.point.y - 470) < 1)
    }

    @Test func itComesTowardYouAndGoesUpFirst() {
        let halfway = ArrowFlight(from: sign, start: 0, length: 1).pose(at: 0.18, to: you)
        #expect(halfway.size > 1.8)
        #expect((136...201).contains(halfway.point.x) && (470...737).contains(halfway.point.y))
        // Above the straight line from the sign to you.
        let straight = 737 + (470 - 737) * (halfway.point.x - 136) / (201 - 136)
        #expect(halfway.point.y < straight)
    }

    @Test func aFlightToTheSamePlaceStaysPut() {
        let pose = ArrowFlight(from: sign, start: 0, length: 1).pose(at: 0.5, to: sign)
        #expect(pose.point == sign.point && pose.turn == 0)
    }
}

struct PlateSpotTests {
    private let edges = PlateSpot.Edges(left: 18, right: 384, top: 170, bottom: 650)
    private let you = HomeCamera.Point(x: 201, y: 400)

    private func spot(_ x: Double, _ y: Double) -> PlateSpot {
        PlateSpot(place: .init(x: x, y: y), you: you, width: 80, edges: edges)
    }

    @Test func aPlaceOnTheMapHasAPost() {
        let spot = spot(100, 300)
        #expect(spot.plate == .init(x: 100, y: 254) && spot.foot == .init(x: 100, y: 300) && spot.arrow == nil)
        // By the edge the plate moves in, but the post doesn't.
        #expect(self.spot(20, 300).plate.x == 58 && self.spot(20, 300).foot.x == 20)
    }

    @Test("A place off the map is at its edge, with an arrow", arguments: [
        (-1000.0, 400.0, 58.0, 400.0, -90.0), (2000, 400, 344, 400, 90), (201, -900, 201, 170, 0), (201, 3000, 201, 650, 180),
    ])
    func offTheMap(x: Double, y: Double, plateX: Double, plateY: Double, arrow: Double) {
        let spot = spot(x, y)
        #expect(abs(spot.plate.x - plateX) < 0.001 && abs(spot.plate.y - plateY) < 0.001)
        #expect(spot.foot == spot.plate)
        #expect(spot.arrow.map { abs($0 - arrow) < 0.001 } == true)
    }

    @Test func aCornerIsOnTheLineToThePlace() {
        let spot = spot(-1000, 1200)
        #expect(abs((spot.plate.y - 400) / (spot.plate.x - 201) - 800 / -1201) < 0.001)
    }

    @Test func aPlaceWhereYouAreOffTheMapStaysInside() {
        // The map was dragged away from both.
        let spot = PlateSpot(place: .init(x: 900, y: 400), you: .init(x: 900, y: 400), width: 80, edges: edges)
        #expect(spot.plate == .init(x: 344, y: 400))
    }
}
