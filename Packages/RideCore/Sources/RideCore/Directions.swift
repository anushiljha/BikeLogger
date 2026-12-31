import Foundation

/// The way to a place: a line with its turns, made from what Apple Maps says about each step.
public struct Directions: Equatable, Sendable {
    /// Apple's words say what to do at the end of a step's line. Of 205 turns on 19 bike routes,
    /// the line bent the way they said at the end of 194, and at the start of only 76.
    public struct Step: Sendable {
        public let words: String
        public let line: [Place]

        public init(words: String, line: [Place]) {
            self.words = words
            self.line = line
        }
    }

    public struct Turn: Equatable, Sendable {
        public enum Kind: Sendable {
            case left, slightLeft, straight, slightRight, right, back, there
        }

        public let kind: Kind
        /// The street you turn onto, or Apple's whole sentence if it says more than that.
        public let words: String
        /// How far along the line it is.
        public let meters: Double
    }

    public let line: [Place]
    public private(set) var turns: [Turn] = []
    let grid: MapGrid
    private let points: [MapPoint]
    /// How far along the line each of its points is.
    private let along: [Double]

    /// Nil without a line to follow.
    public init?(_ steps: [Step]) {
        var line: [Place] = [], ends: [Int] = []
        for step in steps {
            for place in step.line where place != line.last { line.append(place) }
            ends.append(line.count - 1)
        }
        guard line.count > 1 else { return nil }
        self.line = line
        let grid = MapGrid(around: line[0])
        let points = line.map(grid.point)
        self.grid = grid
        self.points = points
        along = zip(points, points.dropFirst()).reduce(into: [0]) { all, ends in
            all.append(all[all.count - 1] + hypot(ends.1.x - ends.0.x, ends.1.y - ends.0.y))
        }
        for (step, end) in zip(steps, ends) where end > 0 {
            if end == line.count - 1 {
                turns.append(Turn(kind: .there, words: step.words, meters: meters))
                break
            }
            turns.append(turn(step.words, at: along[end]))
        }
    }

    public var meters: Double { along[along.count - 1] }

    /// The part you still have to ride.
    public func rest(from meters: Double) -> [Place] {
        [grid.place(point(at: meters))] + zip(line, along).filter { $0.1 > meters }.map(\.0)
    }

    /// Which way the line goes there, in degrees clockwise from north.
    public func heading(at meters: Double) -> Double {
        let start = min(meters, self.meters - 1)
        return bearing(from: point(at: start), to: point(at: start + 20))
    }

    /// The place on the line closest to a point, looking only at a part of the line.
    func closest(to point: MapPoint, from start: Double, to end: Double) -> (meters: Double, away: Double)? {
        var best: (meters: Double, away: Double)?
        for index in points.indices.dropLast() where along[index + 1] >= start && along[index] <= end {
            let a = points[index], b = points[index + 1], length = along[index + 1] - along[index]
            let closest = ((point.x - a.x) * (b.x - a.x) + (point.y - a.y) * (b.y - a.y)) / length
            let meters = min(max(along[index] + min(max(closest, 0), length), start), end)
            let part = (meters - along[index]) / length
            let away = hypot(point.x - a.x - (b.x - a.x) * part, point.y - a.y - (b.y - a.y) * part)
            if away < best?.away ?? .infinity { best = (meters, away) }
        }
        return best
    }

    private func point(at meters: Double) -> MapPoint {
        let next = along.firstIndex { $0 > meters } ?? along.count - 1
        guard next > 0 else { return points[0] }
        let a = points[next - 1], b = points[next]
        let part = min(max((meters - along[next - 1]) / (along[next] - along[next - 1]), 0), 1)
        return MapPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
    }

    private func turn(_ words: String, at meters: Double) -> Turn {
        // "Take a slight left turn onto Mill Avenue"
        let parts = words.components(separatedBy: " onto ")
        let action = parts[0].lowercased()
        let isSlight = action.contains("slight") || action.contains("keep")
        let kind: Turn.Kind = switch action.split(separator: " ").last(where: { ["left", "right", "u-turn", "straight", "ahead"].contains($0) }) {
        case "left": isSlight ? .slightLeft : .left
        case "right": isSlight ? .slightRight : .right
        case "u-turn": .back
        case "straight", "ahead": .straight
        // "Continue onto", or an iPhone that isn't in English. Then the line has to say it.
        default: kind(ofBendAt: meters)
        }
        // "Use the crosswalk and turn left onto" says more than the arrow, and "the path" is no name.
        let isName = parts.count == 2 && !action.contains(" and ") && parts[1].first?.isLowercase == false
        return Turn(kind: kind, words: isName ? parts[1] : words, meters: meters)
    }

    private func kind(ofBendAt meters: Double) -> Turn.Kind {
        let corner = point(at: meters)
        let before = bearing(from: point(at: max(0, meters - 20)), to: corner)
        let after = bearing(from: corner, to: point(at: meters + 20))
        return switch (after - before).remainder(dividingBy: 360) {
        case ..<(-60): .left
        case ..<(-25): .slightLeft
        case ...25: .straight
        case ...60: .slightRight
        default: .right
        }
    }
}

/// In degrees clockwise from north.
private func bearing(from a: MapPoint, to b: MapPoint) -> Double {
    atan2(b.x - a.x, b.y - a.y) * 180 / .pi
}

/// Knows from the GPS fixes how far along the line you are, and whether you've left it.
public struct DirectionsFollower: Equatable, Sendable {
    /// GPS is off by 5 m most of the time, and a bike path can be drawn on the other side of a
    /// wide street.
    static let near = 40.0
    /// This many fixes away from the line, about a second each, are no longer a bad one.
    static let mostMisses = 4
    static let tooFarBack = 100.0

    public let directions: Directions
    /// How far along the line you are.
    public private(set) var meters = 0.0
    public private(set) var isThere = false
    /// You rode on after you got there, so there's nothing left to follow.
    public private(set) var isOver = false
    private var farthest = 0.0
    private var misses = 0
    /// Until you first reach the line, how far you can be from it. A ride can start at a door
    /// that's a long way from the street.
    private var allowed: Double?

    public init(_ directions: Directions) {
        self.directions = directions
    }

    public var hasLeft: Bool { misses >= Self.mostMisses || farthest - meters > Self.tooFarBack }
    public var metersToGo: Double { directions.meters - meters }
    /// The one to do next.
    public var turn: Directions.Turn { directions.turns.first { $0.meters > meters } ?? directions.turns[directions.turns.count - 1] }

    public mutating func add(_ place: Place) {
        let here = directions.grid.point(place)
        if isThere {
            isOver = isOver || directions.closest(to: here, from: directions.meters, to: directions.meters)!.away > 150
            return
        }
        // First around where you were, because a line can cross itself. After a while on the
        // Lock Screen or a short cut you can be anywhere on the rest of it.
        let around = directions.closest(to: here, from: meters - 60, to: meters + 250)!
        let anywhere = around.away <= Self.near ? around : directions.closest(to: here, from: meters, to: directions.meters)!
        if anywhere.away <= Self.near {
            meters = anywhere.meters
            farthest = max(farthest, meters)
            misses = 0
            allowed = Self.near
            isThere = metersToGo < 25
        } else {
            let allowed = allowed ?? anywhere.away + 60
            self.allowed = allowed
            misses = anywhere.away > allowed ? misses + 1 : 0
        }
    }
}

/// "350 feet", "1.2 miles", or "Now" at the corner.
public func turnDistanceText(_ meters: Double) -> String {
    let feet = meters * 3.28084
    return switch feet {
    case ..<40: "Now"
    case ..<1000: "\(max(50, Int((feet / 50).rounded()) * 50)) feet"
    default: "\(miles(fromMeters: meters).formatted(.number.precision(.fractionLength(1)))) miles"
    }
}
