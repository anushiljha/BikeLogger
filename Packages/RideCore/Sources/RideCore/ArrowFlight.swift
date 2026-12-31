import Foundation

/// The arrow of the Start ride sign while it's out on the map.
public struct ArrowPose: Equatable, Sendable {
    public var point: HomeCamera.Point
    /// Where it points, in degrees clockwise from the top of the screen.
    public var turn: Double
    public var size: Double

    public init(point: HomeCamera.Point, turn: Double, size: Double) {
        self.point = point
        self.turn = turn
        self.size = size
    }
}

/// The arrow on its way between the sign and the map: in one curve, coming toward you on the way, and
/// turning to where it's going.
public struct ArrowFlight: Equatable, Sendable {
    let from: ArrowPose
    let start, length: Double

    public init(from: ArrowPose, start: Double, length: Double) {
        self.from = from
        self.start = start
        self.length = length
    }

    public var end: Double { start + length }

    /// `to` can move while it flies, such as your dot on a map that is zooming.
    public func pose(at time: Double, to: ArrowPose) -> ArrowPose {
        guard time < end else { return to }
        let part = settling((time - start) / length), rest = 1 - part
        let a = from.point, b = to.point
        // The curve goes up first, then over.
        let isDown = a.y > b.y, low = max(a.y, b.y), high = min(a.y, b.y)
        let bend = HomeCamera.Point(x: isDown ? a.x : b.x, y: high + (low - high) * 0.3)
        func curve(_ a: Double, _ bend: Double, _ b: Double) -> Double {
            rest * rest * a + 2 * rest * part * bend + part * part * b
        }
        let right = rest * (bend.x - a.x) + part * (b.x - bend.x)
        let down = rest * (bend.y - a.y) + part * (b.y - bend.y)
        // Halfway it points mostly along the curve.
        let halfway = sin(.pi * part)
        let steady = from.turn + (turned(from: from.turn, to: to.turn) - from.turn) * part
        let along = right == 0 && down == 0 ? steady : turned(from: steady, to: atan2(right, -down) * 180 / .pi)
        return ArrowPose(
            point: .init(x: curve(a.x, bend.x, b.x), y: curve(a.y, bend.y, b.y)),
            turn: steady + (along - steady) * halfway * 0.7,
            size: from.size + (to.size - from.size) * part + 0.55 * halfway
        )
    }
}
