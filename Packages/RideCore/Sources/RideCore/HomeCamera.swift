import Foundation

/// How Home looks at the map, which can be turned, dragged and zoomed. It says where a place on the
/// map is on the screen, in points from the top left corner.
public struct HomeCamera: Equatable, Sendable {
    public typealias Point = NearbyMap.Point

    /// The place that is at `spot` on the screen.
    public var middle: MapPoint
    public var spot: Point
    /// Points for each meter.
    public var scale: Double
    /// Which way is up, in degrees clockwise from north. It can go past 360, so that the map turns
    /// the short way.
    public var heading: Double

    public init(middle: MapPoint, spot: Point, scale: Double, heading: Double = 0) {
        self.middle = middle
        self.spot = spot
        self.scale = scale
        self.heading = heading
    }

    public func point(_ place: MapPoint) -> Point {
        let turn = heading * .pi / 180
        let east = (place.x - middle.x) * scale, north = (place.y - middle.y) * scale
        return Point(
            x: spot.x + east * cos(turn) - north * sin(turn), y: spot.y - east * sin(turn) - north * cos(turn)
        )
    }

    /// The other way around: what is under a finger.
    public func place(at point: Point) -> MapPoint {
        let turn = heading * .pi / 180
        let right = (point.x - spot.x) / scale, up = (spot.y - point.y) / scale
        return MapPoint(
            x: middle.x + right * cos(turn) + up * sin(turn), y: middle.y - right * sin(turn) + up * cos(turn)
        )
    }

    /// After a finger has dragged the map this far.
    public func dragged(x: Double, y: Double) -> HomeCamera {
        var camera = self
        camera.middle = place(at: Point(x: spot.x - x, y: spot.y - y))
        return camera
    }

    /// After a pinch. What is under `point` stays there.
    public func zoomed(by factor: Double, around point: Point, within scales: ClosedRange<Double>) -> HomeCamera {
        // One that is already past the end doesn't jump back to it.
        let lowest = min(scales.lowerBound, scale), highest = max(scales.upperBound, scale)
        let zoomed = HomeCamera(
            middle: place(at: point), spot: point, scale: min(max(scale * factor, lowest), highest), heading: heading
        )
        return HomeCamera(middle: zoomed.place(at: spot), spot: spot, scale: zoomed.scale, heading: heading)
    }

    /// Between this camera and another. Zooming goes by how much of the map can be seen, so a place moves
    /// across the screen in a straight line.
    func moved(to other: HomeCamera, part: Double) -> HomeCamera {
        func between(_ a: Double, _ b: Double, _ part: Double) -> Double { a + (b - a) * part }
        let scale = scale * pow(other.scale / scale, part)
        let isZooming = abs(other.scale / self.scale - 1) > 0.001
        let way = isZooming ? (1 / scale - 1 / self.scale) / (1 / other.scale - 1 / self.scale) : part
        return HomeCamera(
            middle: MapPoint(x: between(middle.x, other.middle.x, way), y: between(middle.y, other.middle.y, way)),
            spot: Point(x: between(spot.x, other.spot.x, part), y: between(spot.y, other.spot.y, part)),
            scale: scale,
            heading: between(heading, turned(from: heading, to: other.heading), part)
        )
    }
}

/// A new heading, counted on from the old one so that things turn the short way: from 350 to 370
/// degrees, not back to 10.
public func turned(from old: Double, to new: Double) -> Double {
    old + (new - old).remainder(dividingBy: 360)
}

/// How everything on Home moves: off quickly, then settling, with no bounce. Both go from 0 to 1.
public func settling(_ part: Double) -> Double {
    1 - pow(1 - min(max(part, 0), 1), 3.4)
}

/// A camera on its way to another. Times are in seconds.
public struct CameraMove: Equatable, Sendable {
    public let from: HomeCamera
    public private(set) var to: HomeCamera
    let start, length: Double

    public init(from: HomeCamera, to: HomeCamera, start: Double, length: Double) {
        self.from = from
        self.to = to
        self.start = start
        self.length = length
    }

    /// One that stays where it is.
    public init(_ camera: HomeCamera) {
        self.init(from: camera, to: camera, start: 0, length: 0)
    }

    public var end: Double { start + length }

    public func camera(at time: Double) -> HomeCamera {
        guard time < end else { return to }
        return from.moved(to: to, part: settling((time - start) / length))
    }

    /// The phone turned. A longer move goes on and ends facing the new way.
    public mutating func turn(to heading: Double, at time: Double) {
        let isBusy = time < end - 0.2
        guard isBusy else {
            let now = camera(at: time)
            var next = to
            next.heading = turned(from: now.heading, to: heading)
            self = CameraMove(from: now, to: next, start: time, length: 0.2)
            return
        }
        to.heading = turned(from: to.heading, to: heading)
    }
}
