import Foundation

/// What the ride screen draws around you, in the map's meters. It changes with each GPS fix,
/// and in between `RideCamera` only turns and moves it.
public struct Surroundings: Equatable, Sendable {
    /// How far from you the streets reach, faded out by then.
    public static let reach = 150.0
    /// They're drawn a little farther, because the screen takes a second to follow a fix.
    public static let drawn = 165.0

    public let streets, paths, route: [[MapPoint]]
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
        let signs = squares.flatMap(\.signs).filter {
            hypot($0.point.x - here.x, $0.point.y - here.y) < Self.reach
        }
        crossings = signs.filter { $0.kind == .crossing }
        self.signs = signs.filter { $0.kind != .crossing && $0.isForYou(heading: heading) }
    }
}

/// The parts of a line that come near you, so a long ride isn't drawn from its start.
private func stretches(of line: [MapPoint], near here: MapPoint) -> [[MapPoint]] {
    func isNear(_ a: Double, _ b: Double, _ middle: Double) -> Bool {
        max(a, b) >= middle - Surroundings.drawn && min(a, b) <= middle + Surroundings.drawn
    }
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
