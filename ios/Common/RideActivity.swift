import ActivityKit

/// The ride on the Lock Screen and in the Dynamic Island. The app sends a new state, and
/// iOS decides when to draw it.
nonisolated struct RideActivity: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        /// In m/s, or nil without a recent GPS fix.
        let speed: Double?
        /// Seconds really saved.
        let recorded: Int
        let isRecording: Bool
        /// GPS fixes this ride, about one a second. Only for finding out how often iOS
        /// draws the card while the phone is locked. The map takes its place.
        let fixes: Int
    }
}
