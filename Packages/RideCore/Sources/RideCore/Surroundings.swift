import Foundation

/// What the ride screen draws around you, in the map's meters. It changes with each GPS fix,
/// and in between `RideCamera` only turns and moves it.
public struct Surroundings: Equatable, Sendable {
    /// How far from you the streets reach, faded out by then.
    public static let reach = 150.0
    /// They're drawn a little farther, because the screen takes a second to follow a fix.
    public static let drawn = 165.0
    /// Farther away a street is too faint for a sign to stand beside it.
    static let signReach = 130.0

    public let streets, paths, route: [[MapPoint]]
    /// Outlines, whole even if only a corner is near. A building at the edge of a square of the map
    /// can be in here twice, and an island runs the other way around than its water.
    public let buildings, water, parks: [[MapPoint]]
    public let crossings: [MapSquare.Sign]
    /// The stop signs and traffic lights for someone riding this way.
    public let signs: [MapSquare.Sign]

    /// `heading` is the way you ride, in degrees clockwise from north.
    public init(around here: MapPoint, heading: Double, squares: [MapSquare], route: [MapPoint]) {
        func near(_ lines: [[MapPoint]]) -> [[MapPoint]] {
            lines.flatMap { stretches(of: $0, near: here) }
        }
        let lines = squares.flatMap(\.lines)
        streets = near(lines.filter(\.isStreet).map(\.points))
        paths = near(lines.filter { !$0.isStreet }.map(\.points))
        self.route = near([route])
        func near(outlines: [[MapPoint]]) -> [[MapPoint]] {
            outlines.filter { outline in
                let xs = outline.map(\.x), ys = outline.map(\.y)
                guard let left = xs.min(), let right = xs.max(), let bottom = ys.min(), let top = ys.max() else { return false }
                return isNear(left, right, here.x) && isNear(bottom, top, here.y)
            }
        }
        buildings = near(outlines: squares.flatMap(\.buildings))
        water = near(outlines: squares.flatMap(\.water))
        parks = near(outlines: squares.flatMap(\.parks))
        func isWithin(_ meters: Double, _ sign: MapSquare.Sign) -> Bool {
            hypot(sign.point.x - here.x, sign.point.y - here.y) < meters
        }
        let signs = squares.flatMap(\.signs)
        crossings = signs.filter { $0.kind == .crossing && isWithin(Self.drawn, $0) }
        self.signs = signs.filter {
            $0.kind != .crossing && isWithin(Self.signReach, $0) && $0.isForYou(heading: heading)
        }
    }
}

/// Whether anything from `a` to `b` is drawn when you're at `middle`.
private func isNear(_ a: Double, _ b: Double, _ middle: Double) -> Bool {
    max(a, b) >= middle - Surroundings.drawn && min(a, b) <= middle + Surroundings.drawn
}

/// The parts of a line that come near you, so a long ride isn't drawn from its start.
private func stretches(of line: [MapPoint], near here: MapPoint) -> [[MapPoint]] {
    var stretches: [[MapPoint]] = []
    var isGoingOn = false
    for (a, b) in zip(line, line.dropFirst()) {
        guard isNear(a.x, b.x, here.x), isNear(a.y, b.y, here.y) else {
            isGoingOn = false
            continue
        }
        if !isGoingOn { stretches.append([a]) }
        stretches[stretches.count - 1].append(b)
        isGoingOn = true
    }
    return stretches
}
