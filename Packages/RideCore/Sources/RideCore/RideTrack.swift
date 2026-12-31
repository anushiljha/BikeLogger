/// Where something is on Earth, in degrees.
public struct Place: Hashable, Sendable {
    public let latitude, longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Where a ride has been and how far, from its GPS fixes.
public struct RideTrack: Equatable, Sendable {
    /// In m/s. A parked phone's position wanders, and one of the December rides would have
    /// gained most of a mile that way. So a step only counts if a fix at one end is faster.
    static let moving = 1.0
    /// A quarter mile. A shorter recording was made to try something out.
    static let shortestRide = 402.0

    public private(set) var meters = 0.0
    public private(set) var here: Place?
    /// The way you're riding, in degrees clockwise from north. GPS doesn't know it while
    /// you're stopped, so the last one stays.
    public private(set) var heading: Double?
    /// The way you came, with a place at least every few meters.
    public private(set) var route: [Place] = []
    /// When you were at each place of the route.
    private var times: [Int] = []
    /// How far and how long you were moving, without breaks in the fixes.
    private var movingMeters = 0.0, movingTime = 0
    private var lastTime = 0
    private var lastSpeed = 0.0

    public init() {}

    public var isRealRide: Bool { meters >= Self.shortestRide }

    /// In m/s, while you were moving. Waiting at a light or parked at the end doesn't count.
    public var movingSpeed: Double? {
        movingTime > 0 ? movingMeters / Double(movingTime) * 1000 : nil
    }

    /// Fixes go in oldest first, with the time in milliseconds, the speed in m/s and the
    /// course in degrees.
    public mutating func add(time: Int, place: Place, speed: Double?, course: Double?) {
        let speed = speed ?? 0
        if let here {
            guard time > lastTime else { return }
            // After a break in the fixes, the straight line is the least you can have ridden.
            let isMoving = max(speed, lastSpeed) > Self.moving, isBreak = time - lastTime > 10_000
            if isMoving || isBreak {
                let step = distance(from: here, to: place)
                meters += step
                if !isBreak {
                    movingMeters += step
                    movingTime += time - lastTime
                }
            }
        }
        if let course, speed > Self.moving {
            heading = course
        }
        if route.last.map({ distance(from: $0, to: place) >= 5 && speed > Self.moving }) ?? true {
            route.append(place)
            times.append(time)
        }
        here = place
        lastTime = time
        lastSpeed = speed
    }

    /// A part of the way that wasn't recorded.
    public struct Missing: Equatable, Sendable {
        public let from: Place
        public fileprivate(set) var to: Place
        /// In milliseconds.
        public fileprivate(set) var length: Int
    }

    /// The route, cut where nothing was recorded. The gaps go in oldest first. One before the
    /// first place or after the last isn't on the way, so it's left out.
    public func split(at gaps: [Gap]) -> (ridden: [[Place]], missing: [Missing]) {
        var ridden: [[Place]] = [], missing: [Missing] = []
        var start = 0
        for gap in gaps {
            guard let from = times.lastIndex(where: { $0 <= gap.start }),
                  let to = times.firstIndex(where: { $0 >= gap.end })
            else { continue }
            if from < start {
                // No place was saved since the gap before, so they're one piece of the way.
                missing[missing.count - 1].to = route[to]
                missing[missing.count - 1].length += gap.length
            } else {
                ridden.append(Array(route[start...from]))
                missing.append(Missing(from: route[from], to: route[to], length: gap.length))
            }
            start = to
        }
        ridden.append(Array(route[start...]))
        return (ridden, missing)
    }
}

/// In meters. The Earth counts as flat, which is right to 0.3% over the length of a ride.
public func distance(from start: Place, to end: Place) -> Double {
    let grid = MapGrid(around: start)
    let a = grid.point(start), b = grid.point(end)
    return ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
}
