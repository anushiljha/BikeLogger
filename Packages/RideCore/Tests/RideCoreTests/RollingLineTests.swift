import Foundation
import RideCore
import Testing

struct RollingLineTests {
    private typealias Point = RollingLine.Point

    /// A road that ends in a wheel around 100, 100.
    private let wheel = [Point(x: 0, y: 150)] + (0...120).map { step in
        let angle = (0.5 - 2 * Double(step) / 120) * .pi
        return Point(x: 100 + 50 * cos(angle), y: 100 + 50 * sin(angle))
    }

    /// 0.03 degrees north, then 0.02 east.
    private let ride = [(10.0, 20.0), (10.03, 20.0), (10.03, 20.02)].map { Place(latitude: $0.0, longitude: $0.1) }

    private func line(_ ride: [Place]) -> RollingLine? {
        RollingLine(ride: ride, width: 250, height: 340, middle: Point(x: 200, y: 400), wheel: wheel)
    }

    private func isClose(_ a: Point, _ b: Point, by most: Double = 0.001) -> Bool {
        hypot(a.x - b.x, a.y - b.y) < most
    }

    @Test func theRideIsNorthUpAndFits() throws {
        let points = try #require(line(ride)).ride(until: 1)
        // It's taller than wide, so the height decides how large it is.
        #expect(abs(points[0].y - 570) < 0.001)
        #expect(abs(points.last!.y - 230) < 0.001)
        #expect(points[0].x < points.last!.x)
        #expect(abs((points[0].x + points.last!.x) / 2 - 200) < 0.001)
    }

    @Test func theArrowFollowsTheRide() throws {
        let line = try #require(line(ride))
        #expect(line.ride(until: 0).count == 2)
        #expect(isClose(line.ride(until: 0)[0], line.ride(until: 0)[1]))
        #expect(abs(line.way(at: 0) + .pi / 2) < 0.001)
        #expect(abs(line.way(at: 1).remainder(dividingBy: 2 * .pi)) < 0.001)
    }

    @Test func rollingUpStartsAsTheRideAndEndsAsTheWheel() throws {
        let line = try #require(line(ride))
        for (a, b) in zip(line.points(rolledUp: 0), line.ride(until: 1)) {
            #expect(isClose(a, b))
        }
        let end = line.points(rolledUp: 1)
        #expect(isClose(end[0], wheel[0], by: 0.01))
        #expect(isClose(end.last!, Point(x: 100, y: 150), by: 0.01))
        // Its second half is on the wheel.
        for point in end.suffix(120) {
            #expect(abs(hypot(point.x - 100, point.y - 100) - 50) < 0.1)
        }
    }

    /// Nothing may jump from one frame to the next, whichever way the ride turned.
    @Test func itNeverJumps() throws {
        var loops = [Place(latitude: 10, longitude: 20)]
        for step in 1...300 {
            let angle = Double(step) / 40
            loops.append(Place(latitude: 10 + 0.01 * sin(angle), longitude: 20 + 0.01 * (1 - cos(angle)) + 0.00002 * Double(step)))
        }
        for ride in [ride, loops, loops.reversed()] {
            let line = try #require(line(ride))
            var before = line.points(rolledUp: 0)
            for frame in 1...200 {
                let now = line.points(rolledUp: Double(frame) / 200)
                #expect(zip(before, now).allSatisfy { isClose($0, $1, by: 25) })
                before = now
            }
        }
    }

    /// A ride that wasn't stopped at home goes on with fixes that wander around the house.
    @Test func wanderingAtTheEndDoesNotShakeTheArrow() throws {
        let wandering = (0..<200).map { step in
            Place(latitude: 10.03 + 0.0002 * sin(Double(step) * 2), longitude: 20.02 + 0.0002 * cos(Double(step) * 3))
        }
        let line = try #require(line(ride + wandering))
        for frame in 0..<70 {
            let turn = line.way(at: Double(frame + 1) / 70) - line.way(at: Double(frame) / 70)
            #expect(abs(turn) < .pi / 4)
        }
    }

    @Test func aRideThatWentNowhereHasNoLine() {
        #expect(line([]) == nil)
        #expect(line([ride[0], ride[0]]) == nil)
    }
}
