import Foundation

extension Sequence<MapSquare> {
    /// The street or path you're on: the nearest line that has a name, or nil if none is within `meters`.
    public func namedLine(near here: MapPoint, within meters: Double) -> MapSquare.Line? {
        var nearest: MapSquare.Line?, least = meters
        for line in lazy.flatMap(\.lines) where line.name != nil {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let away = distance(from: here, to: a, b)
                if away <= least { (nearest, least) = (line, away) }
            }
        }
        return nearest
    }
}

/// From a point to the closest place between `a` and `b`.
private func distance(from here: MapPoint, to a: MapPoint, _ b: MapPoint) -> Double {
    let x = b.x - a.x, y = b.y - a.y, squared = x * x + y * y
    let part = squared == 0 ? 0 : min(max(((here.x - a.x) * x + (here.y - a.y) * y) / squared, 0), 1)
    return hypot(a.x + x * part - here.x, a.y + y * part - here.y)
}
