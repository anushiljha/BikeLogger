import Foundation

/// The street you're on, for writing its name along it.
public struct NamedStreet: Equatable, Sendable {
    /// Which of the map's names it has.
    public let name: Int
    /// The streets of one name come in pieces, cut at every square of the map and at many corners. These are
    /// the ones that lead on from yours, joined.
    let line: [MapPoint]
    /// How far along that line you are, in meters.
    let along: Double

    /// One letter: where its middle goes, and which way it reads, in degrees clockwise from north.
    public struct Letter: Equatable, Sendable {
        public let point: MapPoint
        public let heading: Double
    }

    /// Where the letters go: beside you, on the side with more street. `widths` and `gap`, the space around you,
    /// are in meters. A name longer than its street goes on straight past the end.
    /// `isFlipped` has it read the other way, for when it would be upside down.
    public func letters(widths: [Double], gap: Double, isFlipped: Bool) -> [Letter] {
        let long = length(of: line), whole = widths.reduce(0, +)
        let isAhead = long - along >= along
        var next = isAhead ? along + gap : along - gap - whole
        if isFlipped { next += whole }
        return widths.map { width in
            let ends = isFlipped ? (next, next - width) : (next, next + width)
            next = ends.1
            let a = point(at: ends.0), b = point(at: ends.1)
            return Letter(
                point: MapPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
                heading: atan2(b.x - a.x, b.y - a.y) * 180 / .pi
            )
        }
    }

    /// A place on the line, or past its ends.
    private func point(at meters: Double) -> MapPoint {
        var left = meters
        for (index, (a, b)) in zip(line, line.dropFirst()).enumerated() {
            let step = hypot(b.x - a.x, b.y - a.y)
            if step > 0, left <= step || index == line.count - 2 {
                return MapPoint(x: a.x + (b.x - a.x) * left / step, y: a.y + (b.y - a.y) * left / step)
            }
            left -= step
        }
        return line[line.count - 1]
    }
}

/// Whether a name that runs `turn` degrees clockwise from the top of the screen has to read the other way. In
/// between it stays as it was, so that it doesn't flicker on a street that runs straight up.
public func readsBackward(turn: Double, was: Bool) -> Bool {
    // Letters stand upright on a line that runs to the right.
    let lie = abs((turn - 90).remainder(dividingBy: 360))
    return lie > 100 ? true : lie < 80 ? false : was
}

extension Sequence<MapSquare> {
    /// The street or path you're on: the nearest one with a name, up to `meters` away.
    public func namedStreet(near here: MapPoint, within meters: Double) -> NamedStreet? {
        guard let nearest = namedLine(near: here, within: meters), let name = nearest.name else { return nil }
        var pieces = flatMap(\.lines).filter { $0.name == name && $0.points.count > 1 }.map(\.points)
        guard let first = pieces.firstIndex(of: nearest.points) else { return nil }
        var line = pieces.remove(at: first)
        // Onward from the end, and then the same from the start.
        for _ in 1...2 {
            while let next = pieces.next(after: line) {
                line += next.dropFirst()
            }
            line.reverse()
        }
        return NamedStreet(name: name, line: line, along: howFar(along: line, nearestTo: here))
    }

    private func howFar(along line: [MapPoint], nearestTo here: MapPoint) -> Double {
        var best = 0.0, least = Double.infinity, passed = 0.0
        for (a, b) in zip(line, line.dropFirst()) {
            let part = closest(to: here, from: a, to: b)
            let away = hypot(a.x + (b.x - a.x) * part - here.x, a.y + (b.y - a.y) * part - here.y)
            let step = hypot(b.x - a.x, b.y - a.y)
            if away < least { (best, least) = (passed + step * part, away) }
            passed += step
        }
        return best
    }
}

private extension [[MapPoint]] {
    /// Takes out the piece that begins where `line` ends and goes on the straightest, but not back.
    mutating func next(after line: [MapPoint]) -> [MapPoint]? {
        let end = line[line.count - 1], way = heading(line[line.count - 2], end)
        var best: (index: Int, piece: [MapPoint])?, least = 60.0
        for (index, piece) in enumerated() {
            for piece in [piece, piece.reversed()] where hypot(piece[0].x - end.x, piece[0].y - end.y) < 1 {
                let turn = abs((heading(piece[0], piece[1]) - way).remainder(dividingBy: 360))
                if turn < least { (best, least) = ((index, piece), turn) }
            }
        }
        guard let best else { return nil }
        remove(at: best.index)
        return best.piece
    }
}

private func heading(_ a: MapPoint, _ b: MapPoint) -> Double {
    atan2(b.x - a.x, b.y - a.y) * 180 / .pi
}

private func length(of line: [MapPoint]) -> Double {
    zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
}
