import RideCore
import Testing

@Test("The screen only says it's recording when readings are being saved", arguments: [
    // Just started, nothing saved yet.
    (now: 4000, sensorsStarted: 0, lastSaved: 0, status: RideStatus.starting),
    (now: 10_001, sensorsStarted: 0, lastSaved: 0, status: .notRecording),
    (now: 6000, sensorsStarted: 0, lastSaved: 5000, status: .recording),
    // Saving stopped 10 seconds ago, then a moment more.
    (now: 65_000, sensorsStarted: 0, lastSaved: 55_000, status: .recording),
    (now: 65_001, sensorsStarted: 0, lastSaved: 55_000, status: .notRecording),
    // Reopened after a crash: readings from before it prove nothing.
    (now: 62_000, sensorsStarted: 60_000, lastSaved: 55_000, status: .starting),
])
func status(now: Int, sensorsStarted: Int, lastSaved: Int, status: RideStatus) {
    #expect(rideStatus(now: now, sensorsStarted: sensorsStarted, lastSaved: lastSaved) == status)
}
