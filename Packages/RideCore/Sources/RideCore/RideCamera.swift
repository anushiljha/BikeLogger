import Foundation

/// How the ride screen looks at the map, which turns so that you ride up. It says where a
/// place on the map is on the screen, in points from the top left corner.
public struct RideCamera: Equatable, Sendable {
    public typealias Point = NearbyMap.Point

    /// As wide as the iPhone 17 Pro's screen.
    public static let width = 402.0, height = 620.0
    /// While you ride. It's fewer for the whole route.
    public static let pointsPerMeter = 2.0
    /// Where you are while you ride: low, so most of the map is the road ahead.
    static let you = Point(x: 201, y: 470)
    /// The whole route fits in this circle, whichever way it's turned.
    static let routeMiddle = Point(x: 201, y: 335), routeRadius = 176.0
    /// How far the middle of a sign is from the middle of its road.
    static let beside = 30.0

    public var here: MapPoint
    /// In degrees clockwise from north. It can go past 360, see `heading(turnedTo:)`.
    public var heading: Double
    /// 0 shows the streets around you and 1 the whole route.
    public var zoom: Double
    private let middle: MapPoint
    private let wholeScale: Double

    public init(here: MapPoint, heading: Double, zoom: Double, route: [MapPoint]) {
        self.here = here
        self.heading = heading
        self.zoom = zoom
        let places = route + [here]
        let xs = places.map(\.x), ys = places.map(\.y)
        let middle = MapPoint(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2)
        self.middle = middle
        let radius = places.map { hypot($0.x - middle.x, $0.y - middle.y) }.max()!
        // A short route isn't blown up to fill the screen.
        wholeScale = min(Self.pointsPerMeter, Self.routeRadius / radius)
    }

    /// Points for each meter.
    public var scale: Double {
        Self.pointsPerMeter * pow(wholeScale / Self.pointsPerMeter, zoom)
    }

    public func point(_ place: MapPoint) -> Point {
        // The view's middle goes from you to the middle of the route. Going by the scale
        // instead of the zoom makes you move across the screen in a straight line.
        let near = 1 / Self.pointsPerMeter, far = 1 / wholeScale
        let part = far > near ? (1 / scale - near) / (far - near) : zoom
        let turn = heading * .pi / 180
        let east = (place.x - here.x - (middle.x - here.x) * part) * scale
        let north = (place.y - here.y - (middle.y - here.y) * part) * scale
        return Point(
            x: Self.you.x + east * cos(turn) - north * sin(turn),
            y: Self.you.y + (Self.routeMiddle.y - Self.you.y) * zoom - east * sin(turn) - north * cos(turn)
        )
    }

    /// Signs stand on the right side of their road.
    public func point(beside sign: MapSquare.Sign) -> Point {
        let road = point(sign.point), side = sign.angle(from: heading) * .pi / 180
        return Point(x: road.x + Self.beside * cos(side), y: road.y + Self.beside * sin(side))
    }

    /// The new heading, counted on from this one so that the map turns the short way: from
    /// 350 to 370 degrees, not back to 10.
    public func heading(turnedTo new: Double) -> Double {
        heading + (new - heading).remainder(dividingBy: 360)
    }
}
