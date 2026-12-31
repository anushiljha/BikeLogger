import Foundation

/// A past ride that rides out again on Home's map.
public struct RideAgain: Sendable {
    public let line: [MapPoint]
    /// How far along each place of the line is.
    private let along: [Double]

    /// Places closer together than `apart` meters are left out. Nil if it never left its first place.
    public init?(_ route: [MapPoint], apart: Double = 6) {
        line = thinned(route, apart: apart)
        var along = [0.0]
        for (a, b) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
        self.along = along
        guard line.count > 1 else { return nil }
    }

    public var meters: Double { along[along.count - 1] }

    /// Where it has come after this many meters.
    public func point(at meters: Double) -> MapPoint {
        // Halving the ride again and again, since this is asked for every frame.
        var before = 0, after = along.count - 1
        while after - before > 1 {
            let middle = (before + after) / 2
            if along[middle] <= meters { before = middle } else { after = middle }
        }
        let a = line[before], b = line[after]
        let part = min(max((meters - along[before]) / (along[after] - along[before]), 0), 1)
        return MapPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
    }

    /// The way it's riding there, in degrees clockwise from north. It looks a little back, so a wobble in the
    /// GPS doesn't shake it.
    public func heading(at meters: Double) -> Double {
        let a = point(at: max(meters, 15) - 15), b = point(at: max(meters, 15))
        return atan2(b.x - a.x, b.y - a.y) * 180 / .pi
    }
}

/// A line without the places that are too close to the one before to be seen. The last one always stays.
public func thinned(_ line: [MapPoint], apart: Double) -> [MapPoint] {
    guard var kept = line.first, let last = line.last else { return line }
    var thin = [kept]
    for place in line.dropFirst() where hypot(place.x - kept.x, place.y - kept.y) >= apart {
        thin.append(place)
        kept = place
    }
    if kept != last {
        if thin.count > 1 { thin.removeLast() }
        thin.append(last)
    }
    return thin
}
