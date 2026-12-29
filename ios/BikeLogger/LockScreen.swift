import ActivityKit
import Foundation

/// Keeps the ride on the Lock Screen in step with the recorder.
final class LockScreen {
    private var states: AsyncStream<RideActivity.ContentState>.Continuation?

    /// The card appears with the first `show`, which has to come while the app is on screen.
    func begin() {
        // Only the newest state matters. If iOS is slow to take one, the older ones are dropped.
        let (stream, states) = AsyncStream.makeStream(
            of: RideActivity.ContentState.self, bufferingPolicy: .bufferingNewest(1)
        )
        self.states = states
        Task { await Self.draw(stream) }
    }

    func show(_ state: RideActivity.ContentState) {
        states?.yield(state)
    }

    func end() {
        states?.finish()
        states = nil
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
            // what lets it say "Not recording".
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
