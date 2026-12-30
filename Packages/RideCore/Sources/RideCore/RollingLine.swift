import Foundation

/// The line on the splash screen: a ride that rolls up into the back wheel of a bike. Both
/// are cut into the same number of steps. Rolling up turns each step from its way in the
/// ride to its way in the wheel, so the line bends like a rope.
public struct RollingLine: Sendable {
    public typealias Point = NearbyMap.Point

    static let steps = 240
    /// In points. The line is wider, so a smaller wobble can't be seen, but it would shake the arrow.
    static let wobble = 8.0

    private let ride, wheel: Steps

    /// The ride is drawn north up, as large as fits in `width` and `height` around `middle`.
    /// `wheel` is the line as it ends. Nil if the ride never left its first place.
    public init?(ride: [Place], width: Double, height: Double, middle: Point, wheel: [Point]) {
        guard let first = ride.first else { return nil }
        let places = ride.map(MapGrid(around: first).point)
        let xs = places.map(\.x), ys = places.map(\.y)
        let left = xs.min()!, right = xs.max()!, bottom = ys.min()!, top = ys.max()!
        guard left < right || bottom < top else { return nil }
        let scale = min(width / max(right - left, 1), height / max(top - bottom, 1))

        self.wheel = Steps(wheel)
        var line: [Point] = []
        for place in places {
            let point = Point(
                x: middle.x + (place.x - (left + right) / 2) * scale,
                y: middle.y - (place.y - (bottom + top) / 2) * scale
            )
            if line.last.map({ hypot(point.x - $0.x, point.y - $0.y) >= Self.wobble }) ?? true {
                line.append(point)
            }
        }
        var steps = Steps(line)
        // Whole turns don't change the ride, and with the right number the line bends the least.
        let turns = ((self.wheel.averageWay - steps.averageWay) / (2 * .pi)).rounded()
        steps.ways = steps.ways.map { $0 + turns * 2 * .pi }
        self.ride = steps
    }

    /// The ride up to where the arrow is after this part of it, from 0 to 1.
    public func ride(until part: Double) -> [Point] {
        let far = part * Double(Self.steps), step = min(Int(far), Self.steps - 1)
        let a = ride.points[step], b = ride.points[step + 1]
        return ride.points[...step] + [between(a, b, far - Double(step))]
    }

    /// The way the arrow points there, in radians clockwise from right. It looks a little back
    /// and ahead, so a wobble in the GPS doesn't shake it.
    public func way(at part: Double) -> Double {
        let step = Int(part * Double(Self.steps))
        let near = ride.ways[max(0, step - 7)..<min(Self.steps, step + 8)]
        return near.reduce(0, +) / Double(near.count)
    }

    /// The whole line, from the ride at 0 to the wheel at 1.
    public func points(rolledUp part: Double) -> [Point] {
        var line = [Point(x: 0, y: 0)]
        for step in 0..<Self.steps {
            // The front of the line bends first, and the rest follows.
            let late = 0.5 * (1 - Double(step) / Double(Self.steps))
            let way = between(ride.ways[step], wheel.ways[step], easeInOut(1.5 * part - late))
            let length = between(ride.lengths[step], wheel.lengths[step], easeInOut(part))
            line.append(Point(x: line[step].x + length * cos(way), y: line[step].y + length * sin(way)))
        }
        // Its middle goes straight from where the ride's was to where the wheel's is.
        let now = middle(of: line), goal = between(middle(of: ride.points), middle(of: wheel.points), easeInOut(part))
        return line.map { Point(x: $0.x - now.x + goal.x, y: $0.y - now.y + goal.y) }
    }
}

/// Slow at both ends, from 0 to 1.
public func easeInOut(_ part: Double) -> Double {
    let part = min(max(part, 0), 1)
    return part < 0.5 ? 4 * pow(part, 3) : 1 - pow(2 - 2 * part, 3) / 2
}

/// A line cut into steps that are equally long along it.
private struct Steps {
    var points: [NearbyMap.Point] = []
    /// In radians, and counted on past half a turn, so that neighbors never differ by more.
    var ways: [Double] = []
    var lengths: [Double] = []

    var averageWay: Double { ways.reduce(0, +) / Double(ways.count) }

    init(_ line: [NearbyMap.Point]) {
        // How far along the line each of its points is.
        var along = [0.0]
        for (a, b) in zip(line, line.dropFirst()) {
            along.append(along.last! + hypot(b.x - a.x, b.y - a.y))
        }
        var next = 1
        for step in 0...RollingLine.steps {
            let far = along.last! * Double(step) / Double(RollingLine.steps)
            while next < line.count - 1, along[next] <= far { next += 1 }
            points.append(between(line[next - 1], line[next], (far - along[next - 1]) / (along[next] - along[next - 1])))
        }
        for (a, b) in zip(points, points.dropFirst()) {
            let way = atan2(b.y - a.y, b.x - a.x), before = ways.last ?? way
            ways.append(before + (way - before).remainder(dividingBy: 2 * .pi))
            lengths.append(hypot(b.x - a.x, b.y - a.y))
        }
    }
}

private func between(_ a: Double, _ b: Double, _ part: Double) -> Double {
    a + (b - a) * part
}

private func between(_ a: NearbyMap.Point, _ b: NearbyMap.Point, _ part: Double) -> NearbyMap.Point {
    .init(x: between(a.x, b.x, part), y: between(a.y, b.y, part))
}

private func middle(of points: [NearbyMap.Point]) -> NearbyMap.Point {
    .init(
        x: points.map(\.x).reduce(0, +) / Double(points.count),
        y: points.map(\.y).reduce(0, +) / Double(points.count)
    )
}
