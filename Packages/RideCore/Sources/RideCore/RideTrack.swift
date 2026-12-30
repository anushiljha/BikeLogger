/// Where something is on Earth, in degrees.
public struct Place: Equatable, Sendable {
    public let latitude, longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Where a ride has been and how far, from its GPS fixes.
public struct RideTrack: Sendable {
    /// In m/s. A parked phone's position wanders, and one of the December rides would have
    /// gained most of a mile that way. So a step only counts if a fix at one end is faster.
    private static let moving = 1.0

    public private(set) var meters = 0.0
    public private(set) var here: Place?
    /// The way you're riding, in degrees clockwise from north. GPS doesn't know it while
    /// you're stopped, so the last one stays.
    public private(set) var heading: Double?
    /// The way you came, with a place at least every few meters.
    public private(set) var route: [Place] = []
    private var lastTime = 0
    private var lastSpeed = 0.0

    public init() {}

    /// Fixes go in oldest first, with the time in milliseconds, the speed in m/s and the
    /// course in degrees.
    public mutating func add(time: Int, place: Place, speed: Double?, course: Double?) {
        let speed = speed ?? 0
        if let here {
            guard time > lastTime else { return }
            // After a break in the fixes, the straight line is the least you can have ridden.
            if max(speed, lastSpeed) > Self.moving || time - lastTime > 10_000 {
                meters += distance(from: here, to: place)
            }
        }
        if let course, speed > Self.moving {
            heading = course
        }
        if route.last.map({ distance(from: $0, to: place) >= 5 && speed > Self.moving }) ?? true {
            route.append(place)
        }
        here = place
        lastTime = time
        lastSpeed = speed
    }
}

/// In meters. The Earth counts as flat, which is right to 0.3% over the length of a ride.
func distance(from start: Place, to end: Place) -> Double {
    let grid = MapGrid(around: start)
    let a = grid.point(start), b = grid.point(end)
    return ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
}
