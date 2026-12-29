import ActivityKit
import Foundation
import Persistence
import RideCore

/// Keeps the ride on the Lock Screen in step with the recorder.
final class LockScreen {
    private var states: AsyncStream<RideActivity.ContentState>.Continuation?
    /// Nil until your PC has sent one. The card then has your route without the streets.
    private var map: StreetMap?

    /// The card appears with the first `show`, which has to come while the app is on screen.
    func begin() {
        // Only the newest state matters. If iOS is slow to take one, the older ones are dropped.
        let (stream, states) = AsyncStream.makeStream(
            of: RideActivity.ContentState.self, bufferingPolicy: .bufferingNewest(1)
        )
        self.states = states
        map = try? StreetMap(url: MapFile.url)
        Task { await Self.draw(stream) }
    }

    func show(speed: Double?, coverage: RideCoverage, isRecording: Bool, track: RideTrack) {
        states?.yield(RideActivity.ContentState(
            speed: speed, meters: track.meters, recorded: coverage.recorded / 1000,
            lastSaved: Date(timeIntervalSince1970: Double(coverage.end) / 1000),
            isRecording: isRecording, map: nearby(track)
        ))
    }

    func end() {
        states?.finish()
        states = nil
        map = nil
    }

    private func nearby(_ track: RideTrack) -> Data {
        guard let place = track.here else { return Data() }
        let grid = map?.grid ?? MapGrid(around: place)
        let here = grid.point(place)
        let squares = (try? map?.squares(within: NearbyMap.reach, of: here)) ?? []
        return Data(NearbyMap(
            around: here, heading: track.heading ?? 0, squares: squares, route: track.route.map(grid.point)
        ).packed)
    }

    /// One at a time, so an old state can't arrive after a newer one. It's off the main
    /// actor because an `Activity` can't cross actors.
    private nonisolated static func draw(_ states: AsyncStream<RideActivity.ContentState>) async {
        // A ride that was cut off leaves its card behind.
        for old in Activity<RideActivity>.activities {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        var activity: Activity<RideActivity>?
        for await state in states {
            // If the app dies, nothing takes this card down or corrects it. Going stale is
            // what lets it say "Not recording". iOS can take minutes to notice, so until then
            // it's the time since the last save, which iOS counts, that shows it.
            let content = ActivityContent(state: state, staleDate: .now + 30)
            if let activity {
                await activity.update(content)
            } else {
                // It fails when Live Activities are turned off in Settings. The ride goes on
                // without one, and the next state tries again.
                activity = try? Activity.request(attributes: RideActivity(), content: content)
            }
        }
        await activity?.end(nil, dismissalPolicy: .immediate)
    }
}
