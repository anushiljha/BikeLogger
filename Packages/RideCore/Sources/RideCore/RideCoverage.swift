/// A stretch of a ride with no readings. Times are in milliseconds.
public struct Gap: Equatable, Sendable {
    public let start: Int
    public let end: Int

    public var length: Int { end - start }
}

/// How much of a ride was really recorded. Times are in milliseconds.
public struct RideCoverage: Equatable, Sendable {
    public let length: Int
    public let gaps: [Gap]

    /// `readings` holds the time of each reading, oldest first. The ride's own start
    /// and end count too, so a recorder that starts late or dies early shows up as a gap.
    public init(start: Int, end: Int, readings: [Int]) {
        var gaps: [Gap] = []
        var previous = start
        for time in readings + [end] {
            if time - previous > 1000 {
                gaps.append(Gap(start: previous, end: time))
            }
            previous = time
        }
        self.length = end - start
        self.gaps = gaps
    }

    public var lost: Int { gaps.reduce(0) { $0 + $1.length } }
    public var recorded: Int { length - lost }
    public var longestGap: Int { gaps.map(\.length).max() ?? 0 }
}
