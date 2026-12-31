import Foundation

/// Where a place's name plate goes on Home: on a post at the place, or at the edge of the map with an
/// arrow, if the place is farther than the map shows.
public struct PlateSpot: Equatable, Sendable {
    /// Where plates can be: under the words, and above the Start ride sign.
    public struct Edges: Sendable {
        let left, right, top, bottom: Double

        public init(left: Double, right: Double, top: Double, bottom: Double) {
            self.left = left
            self.right = right
            self.top = top
            self.bottom = bottom
        }
    }

    /// From the middle of the plate down to the place.
    public static let post = 46.0

    /// The middle of the plate.
    public let plate: HomeCamera.Point
    /// Where the arrow snaps on: the foot of the post, or the plate itself at the edge.
    public let foot: HomeCamera.Point
    /// Where the place is from there, in degrees clockwise from the top of the screen. Nil on a post.
    public let arrow: Double?

    /// `place` and `you` are places on the screen, and `width` is the plate's own.
    public init(place: HomeCamera.Point, you: HomeCamera.Point, width: Double, edges: Edges) {
        let left = edges.left + width / 2, right = max(left, edges.right - width / 2)
        func across(_ x: Double) -> Double { min(max(x, left), right) }
        let isOnMap = place.x > edges.left - 6 && place.x < edges.right + 6
            && place.y > edges.top + 20 && place.y < edges.bottom + 5
        if isOnMap {
            plate = .init(x: across(place.x), y: place.y - Self.post)
            foot = place
            arrow = nil
            return
        }
        // On the line from you to the place, as far as it goes on the map.
        let from = HomeCamera.Point(x: across(you.x), y: min(max(you.y, edges.top), edges.bottom))
        let x = place.x - from.x, y = place.y - from.y
        var part = Double.infinity
        if x != 0 { part = min(part, ((x > 0 ? right : left) - from.x) / x) }
        if y != 0 { part = min(part, ((y > 0 ? edges.bottom : edges.top) - from.y) / y) }
        plate = part.isFinite ? .init(x: from.x + x * part, y: from.y + y * part) : from
        foot = plate
        arrow = atan2(x, -y) * 180 / .pi
    }
}
