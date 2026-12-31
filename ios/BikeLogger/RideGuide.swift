import MapKit
import Observation
import RideCore

/// Leads you to a place during a ride, if you asked for it. It never touches the recording.
@Observable
final class RideGuide {
    private(set) var place: MKMapItem?
    private(set) var name = ""
    /// Where you are on the route. Nil on a ride without directions.
    private(set) var follower: DirectionsFollower?
    private(set) var hasNoSignal = false
    /// For the whole route, in seconds.
    private var length = 0.0
    private var search: Task<Void, Never>?

    /// Apple's time for what's left of the route.
    var arrival: Date {
        guard let follower else { return .now }
        return .now + length * follower.metersToGo / follower.directions.meters
    }

    func start(_ route: BikeRoute, to place: MKMapItem, name: String) {
        end()
        self.place = place
        self.name = name
        follow(route)
    }

    func end() {
        stopSearching()
        place = nil
        follower = nil
    }

    /// Called with each GPS fix while the app is on screen. On the Lock Screen there are no turns,
    /// so nothing is asked of Apple there.
    func rode(to here: Place) {
        guard follower != nil else { return }
        follower!.add(here)
        if follower!.isOver {
            end()
        } else if !follower!.hasLeft {
            stopSearching()
        } else if search == nil {
            search = Task { await findNewRoute() }
        }
    }

    private func follow(_ route: BikeRoute) {
        follower = DirectionsFollower(route.directions)
        length = route.seconds
    }

    private func stopSearching() {
        search?.cancel()
        search = nil
        hasNoSignal = false
    }

    private func findNewRoute() async {
        while let place, !Task.isCancelled {
            let route = try? await BikeRoute.find(to: place).first
            // You can be back on the old one by now.
            guard !Task.isCancelled else { return }
            if let route {
                follow(route)
                stopSearching()
                return
            }
            hasNoSignal = true
            try? await Task.sleep(for: .seconds(15))
        }
    }
}
