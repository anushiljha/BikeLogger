import Foundation

/// How many meters went over roads you had never ridden. The rides go in oldest first, and
/// only those from `first` on are counted; the ones before just say where you had been.
public func metersOnNewRoads(_ rides: [[Place]], from first: Int) -> Double {
    guard let start = rides.lazy.compactMap(\.first).first else { return 0 }
    let grid = MapGrid(around: start)
    var ridden = Ridden()
    var meters = 0.0
    for (index, ride) in rides.enumerated() {
        let places = ride.map(grid.point)
        // The road just behind you doesn't count as ridden yet, or no road would ever be new.
        // It does once you're 100 m on, so riding back the same way adds nothing.
        var along = [0.0], behind = 0
        for (last, place) in zip(places, places.dropFirst()) {
            let step = hypot(place.x - last.x, place.y - last.y)
            along.append(along[along.count - 1] + step)
            while along[behind] < along[along.count - 1] - 100 {
                ridden.add(places[behind])
                behind += 1
            }
            if index >= first, !ridden.isNear(place) { meters += step }
        }
        places[behind...].forEach { ridden.add($0) }
    }
    return meters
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
