import ActivityKit
import Foundation

/// The ride on the Lock Screen and in the Dynamic Island. The app sends a new state about
/// once a second, and iOS draws it.
nonisolated struct RideActivity: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        /// In m/s, or nil without a recent GPS fix.
        let speed: Double?
        let meters: Double
        /// Seconds really saved.
        let recorded: Int
        let lastSaved: Date
        let isRecording: Bool
        /// A packed `NearbyMap`, since iOS allows only 4 KB in all. Empty until the first fix.
        let map: Data
    }
}
