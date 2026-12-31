import Foundation

/// Puts places on the map in a box on the screen, north up and as large as fits.
public struct MapFit: Sendable {
    public typealias Point = NearbyMap.Point

    /// Points on the screen for each meter.
    public let scale: Double
    public let middle: MapPoint
    private let boxMiddle: Point

    /// `margin` stays free on every side. Nil without places. A short ride isn't blown up to
    /// fill the box, so `scale` is never over 2.
    public init?(_ places: [MapPoint], width: Double, height: Double, margin: Double = 0) {
        let xs = places.map(\.x), ys = places.map(\.y)
        guard let left = xs.min(), let right = xs.max(), let bottom = ys.min(), let top = ys.max() else { return nil }
        middle = MapPoint(x: (left + right) / 2, y: (bottom + top) / 2)
        boxMiddle = Point(x: width / 2, y: height / 2)
        scale = max(0, min(
            2, (width - 2 * margin) / max(right - left, 1), (height - 2 * margin) / max(top - bottom, 1)
        ))
    }

    public func point(_ place: MapPoint) -> Point {
        Point(x: boxMiddle.x + (place.x - middle.x) * scale, y: boxMiddle.y - (place.y - middle.y) * scale)
    }

    /// A line without the places that are too close to the one before to be seen, since a ride
    /// has thousands. The last one always stays, in place of one too close to it.
    public func line(_ places: [MapPoint], apart: Double = 1.5) -> [Point] {
        var line: [Point] = []
        for (index, place) in places.enumerated() {
            let point = point(place)
            let isFar = line.last.map { hypot(point.x - $0.x, point.y - $0.y) >= apart } ?? true
            guard isFar || index == places.count - 1 else { continue }
            if !isFar, line.count > 1 { line.removeLast() }
            line.append(point)
        }
        return line
    }
}
