import Foundation

/// The roads of one ride that you had never ridden before.
public struct NewRoads: Equatable, Sendable {
    /// In meters. New for less than this is GPS putting you off to the side, and old for less
    /// is a road you only crossed.
    static let shortest = 100.0

    public private(set) var stretches: [[Place]] = []
    public var meters = 0.0

    public init() {}

    /// The new roads of each ride. The rides go in oldest first, each in the pieces that were
    /// recorded, since nobody knows where you rode in between.
    public static func find(in rides: [[[Place]]]) -> [NewRoads] {
        guard let start = rides.joined().lazy.compactMap(\.first).first else { return rides.map { _ in NewRoads() } }
        let grid = MapGrid(around: start)
        var ridden = Ridden()
        return rides.map { pieces in
            var new = NewRoads()
            for piece in pieces { new.add(piece, on: grid, &ridden) }
            return new
        }
    }

    private mutating func add(_ piece: [Place], on grid: MapGrid, _ ridden: inout Ridden) {
        let places = piece.map(grid.point)
        var along = [0.0], behind = 0
        var found: [ClosedRange<Int>] = []
        for index in places.indices.dropFirst() {
            let last = places[index - 1], place = places[index]
            along.append(along[index - 1] + hypot(place.x - last.x, place.y - last.y))
            // The road just behind you doesn't count as ridden yet, or no road would ever be new.
            // It does once you're 100 m on, so riding back the same way adds nothing.
            while along[behind] < along[index] - 100 {
                ridden.add(places[behind])
                behind += 1
            }
            guard !ridden.isNear(place) else { continue }
            if let before = found.last, along[index - 1] - along[before.upperBound] < Self.shortest {
                found[found.count - 1] = before.lowerBound...index
            } else {
                found.append(index - 1...index)
            }
        }
        places[behind...].forEach { ridden.add($0) }
        for stretch in found {
            let length = along[stretch.upperBound] - along[stretch.lowerBound]
            guard length >= Self.shortest else { continue }
            stretches.append(Array(piece[stretch]))
            meters += length
        }
    }
}

/// Where you've been, in squares of 20 m. A place counts as ridden if you've been in its
/// square or one beside it, because GPS puts the same road a few meters off each time.
private struct Ridden {
    private struct Square: Hashable {
        let x, y: Int
    }

    private var squares: Set<Square> = []

    private static func square(of place: MapPoint) -> Square {
        Square(x: Int((place.x / 20).rounded(.down)), y: Int((place.y / 20).rounded(.down)))
    }

    mutating func add(_ place: MapPoint) {
        squares.insert(Self.square(of: place))
    }

    func isNear(_ place: MapPoint) -> Bool {
        let middle = Self.square(of: place)
        return (-1...1).contains { x in
            (-1...1).contains { y in squares.contains(Square(x: middle.x + x, y: middle.y + y)) }
        }
    }
}
