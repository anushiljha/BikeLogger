import Foundation

/// The small map on the Lock Screen: what's within 150 m of you, turned so that you ride
/// up. It's in the card's own points, from its top left corner.
public struct NearbyMap: Sendable {
    public static let width = 172.0, height = 160.0
    /// Where you are: low, so most of the map is the road ahead.
    public static let you = Point(x: 86, y: 116)
    /// How far from you the streets reach, faded out by then.
    public static let radius = 100.0
    public static let reach = 150.0

    /// How far past its edges lines go on, so their round ends don't show.
    static let margin = 6.0
    /// How far the middle of a sign is from the middle of its road.
    static let beside = 22.0
    /// Room for half a sign, so none is cut off at an edge.
    static let halfSign = 17.0

    public struct Point: Equatable, Sendable {
        public let x, y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Line: Equatable, Sendable {
        public enum Kind: UInt8, Sendable {
            case path, street, route
        }

        public let kind: Kind
        public let points: [Point]
    }

    public struct Sign: Equatable, Sendable {
        public let kind: MapSquare.Sign.Kind
        public let point: Point
        /// How far a crossing's road is turned, in degrees clockwise. The others stand upright.
        public let angle: Double
    }

    public private(set) var lines: [Line] = []
    public private(set) var signs: [Sign] = []

    /// `heading` is the way you ride, in degrees clockwise from north.
    public init(around here: MapPoint, heading: Double, squares: [MapSquare], route: [MapPoint]) {
        let turn = heading * .pi / 180
        func drawn(_ point: MapPoint) -> Point {
            let scale = Self.radius / Self.reach
            let east = (point.x - here.x) * scale, north = (point.y - here.y) * scale
            return Point(
                x: Self.you.x + east * cos(turn) - north * sin(turn),
                y: Self.you.y - east * sin(turn) - north * cos(turn)
            )
        }

        func add(_ points: [MapPoint], as kind: Line.Kind) {
            for piece in clipped(points.map(drawn)) {
                lines.append(Line(kind: kind, points: simplified(piece)))
            }
        }
        // The most important first, for when it doesn't all fit.
        add(route + [here], as: .route)
        for isStreet in [true, false] {
            for line in squares.flatMap(\.lines) where line.isStreet == isStreet {
                add(line.points, as: isStreet ? .street : .path)
            }
        }

        for sign in squares.flatMap(\.signs) {
            var angle = 0.0
            var point = drawn(sign.point)
            if let own = sign.heading {
                // From -180 to 180.
                angle = (own - heading).remainder(dividingBy: 360)
            }
            if sign.kind != .crossing {
                // One that faces another road isn't for you.
                guard abs(angle) <= 60 else { continue }
                let side = angle * .pi / 180
                point = Point(x: point.x + Self.beside * cos(side), y: point.y + Self.beside * sin(side))
                angle = 0
            }
            guard (Self.halfSign...Self.width - Self.halfSign).contains(point.x),
                  (Self.halfSign...Self.height - Self.halfSign).contains(point.y),
                  hypot(point.x - Self.you.x, point.y - Self.you.y) < Self.radius
            else { continue }
            signs.append(Sign(kind: sign.kind, point: point, angle: angle))
        }
    }
}

// MARK: Packing

extension NearbyMap {
    /// iOS allows 4 KB for everything an update says, and turning bytes into text adds a third.
    static let mostBytes = 2500
    private static let step = 0.75

    /// A line is its kind, how many points it has, and the points. A sign is 10 more than its
    /// kind, its angle in steps of 2 degrees, and its point. A point is x and y, 1 byte each.
    public var packed: [UInt8] {
        func byte(_ value: Double) -> UInt8 {
            UInt8(((value + Self.margin) / Self.step).rounded())
        }
        func bytes(_ point: Point) -> [UInt8] { [byte(point.x), byte(point.y)] }

        let signs = signs.map { sign in
            [10 + sign.kind.rawValue, UInt8((sign.angle + 180) / 2), byte(sign.point.x), byte(sign.point.y)]
        }
        let lines = lines.flatMap { line in
            // The count is one byte, so a longer line goes in parts that share a point.
            stride(from: 0, to: line.points.count - 1, by: 254).map { start in
                let part = line.points[start..<min(start + 255, line.points.count)]
                return [line.kind.rawValue, UInt8(part.count)] + part.flatMap(bytes)
            }
        }
        return (signs + lines).reduce(into: []) { all, next in
            if all.count + next.count <= Self.mostBytes { all += next }
        }
    }

    public init(packed: [UInt8]) {
        func value(_ byte: UInt8) -> Double { Double(byte) * Self.step - Self.margin }
        var next = 0
        while next + 4 <= packed.count {
            if let kind = Line.Kind(rawValue: packed[next]) {
                let first = next + 2, end = first + 2 * Int(packed[next + 1])
                guard end <= packed.count else { return }
                lines.append(Line(kind: kind, points: stride(from: first, to: end, by: 2).map {
                    Point(x: value(packed[$0]), y: value(packed[$0 + 1]))
                }))
                next = end
            } else if let kind = MapSquare.Sign.Kind(rawValue: packed[next] &- 10) {
                signs.append(Sign(
                    kind: kind, point: Point(x: value(packed[next + 2]), y: value(packed[next + 3])),
                    angle: Double(packed[next + 1]) * 2 - 180
                ))
                next += 4
            } else {
                return
            }
        }
    }
}

// MARK: Lines

/// The parts of a line that are inside the map, margin included.
private func clipped(_ line: [NearbyMap.Point]) -> [[NearbyMap.Point]] {
    typealias Point = NearbyMap.Point
    let low = -NearbyMap.margin
    let right = NearbyMap.width + NearbyMap.margin, bottom = NearbyMap.height + NearbyMap.margin
    var pieces: [[Point]] = []
    for (a, b) in zip(line, line.dropFirst()) {
        // How much of the way from a to b is inside, from 0 to 1.
        var enter = 0.0, leave = 1.0
        for (start, end, most) in [(a.x, b.x, right), (a.y, b.y, bottom)] {
            let change = end - start
            if change == 0 {
                if start < low || start > most { leave = -1 }
            } else {
                let ends = [(low - start) / change, (most - start) / change].sorted()
                enter = max(enter, ends[0])
                leave = min(leave, ends[1])
            }
        }
        guard enter < leave else { continue }
        func at(_ part: Double) -> Point {
            part == 1 ? b : Point(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
        }
        if enter == 0, pieces.last?.last == a {
            pieces[pieces.count - 1].append(at(leave))
        } else {
            pieces.append([at(enter), at(leave)])
        }
    }
    return pieces
}

/// Leaves out the points that would move the line by less than a pixel or so
/// (Douglas-Peucker).
private func simplified(_ line: [NearbyMap.Point]) -> [NearbyMap.Point] {
    var kept = Set([0, line.count - 1])
    var open = [(0, line.count - 1)]
    while let (first, last) = open.popLast() {
        let a = line[first], b = line[last]
        let x = b.x - a.x, y = b.y - a.y
        var farthest = 0, most = 0.5
        for index in first..<last where index > first {
            let p = line[index]
            // How much of the way from a to b is closest to p. It stops at the ends, or a road
            // ridden out and back would lose its far end.
            let part = x == 0 && y == 0 ? 0 : min(max(((p.x - a.x) * x + (p.y - a.y) * y) / (x * x + y * y), 0), 1)
            let away = hypot(p.x - a.x - x * part, p.y - a.y - y * part)
            if away > most {
                (farthest, most) = (index, away)
            }
        }
        if farthest > 0 {
            kept.insert(farthest)
            open += [(first, farthest), (farthest, last)]
        }
    }
    return kept.sorted().map { line[$0] }
}
