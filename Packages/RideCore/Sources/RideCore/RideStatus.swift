/// What the screen says while a ride is open.
public enum RideStatus: Equatable, Sendable {
    case starting
    case recording
    case notRecording
}

/// "Recording" needs proof: a reading saved since the sensors started, and in the last
/// 10 seconds. Times are in milliseconds.
public func rideStatus(now: Int, sensorsStarted: Int, lastSaved: Int) -> RideStatus {
    if lastSaved > sensorsStarted && now - lastSaved <= 10_000 {
        return .recording
    }
    return now - sensorsStarted <= 10_000 ? .starting : .notRecording
}
