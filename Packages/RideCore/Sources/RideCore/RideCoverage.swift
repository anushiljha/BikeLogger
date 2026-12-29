/// A stretch of a ride with no readings. Times are in milliseconds.
public struct Gap: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    public var length: Int { end - start }
}

/// How much of a ride was really recorded. Times are in milliseconds.
public struct RideCoverage: Equatable, Sendable {
    public let start: Int
    public private(set) var end: Int
    public private(set) var gaps: [Gap] = []

    /// `readings` holds the time of each reading, oldest first. The ride's own start
    /// and end count too, so a recorder that starts late or dies early shows up as a gap.
    public init(start: Int, end: Int, readings: [Int]) {
        self.start = start
        self.end = start
        for time in readings + [end] {
            advance(to: time)
        }
    }

    /// For a ride whose gaps were found while it was recorded.
    public init(start: Int, end: Int, gaps: [Gap]) {
        self.start = start
        self.end = end
        self.gaps = gaps
    }

    /// Moves the end to the next reading, or to the moment the ride stopped.
    public mutating func advance(to time: Int) {
        if time - end > 1000 {
            gaps.append(Gap(start: end, end: time))
        }
        end = time
    }

    public var length: Int { end - start }
    public var lost: Int { gaps.reduce(0) { $0 + $1.length } }
    public var recorded: Int { length - lost }
    public var longestGap: Int { gaps.map(\.length).max() ?? 0 }
}
