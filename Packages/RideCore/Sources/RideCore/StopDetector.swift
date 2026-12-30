/// Works out from the GPS speeds when a ride is over, for when Stop is forgotten. Times are
/// in milliseconds.
public struct StopDetector: Sendable {
    public enum State: Equatable, Sendable {
        /// Riding, or stopped for less than 2 minutes, or not set off yet.
        case going
        case paused
        case ended
    }

    public private(set) var state = State.going
    private var fastInARow = 0
    /// Where the 2 minutes count from. It's nil until you've set off, so getting ready can
    /// take as long as it likes.
    private var countingFrom: Int?
    private var lastFix: Int?

    public init() {}

    /// Fixes go in oldest first, with the speed in m/s, or nil when GPS couldn't tell.
    public mutating func add(time: Int, speed: Double?) {
        guard state != .ended else { return }
        // One fast fix can be a mistake, and walking the bike is slower than 2 m/s.
        fastInARow = (speed ?? 0) > 2 ? fastInARow + 1 : 0
        let isRiding = fastInARow >= 10
        // Nobody knows what happened while GPS was gone, so it can't count as standing still.
        let lostGPS = time - (lastFix ?? time) > 10_000
        lastFix = time
        if isRiding || (lostGPS && countingFrom != nil) {
            countingFrom = time
        }
        guard let countingFrom else { return }
        switch time - countingFrom {
        case 180_000...: state = .ended
        case 120_000...: state = .paused
        default: state = .going
        }
    }
}
