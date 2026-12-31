import MapKit
import RideCore

/// One way to a place, from Apple Maps. Apple allows its routes only on its own map, so it's never
/// drawn on ours.
struct BikeRoute: Identifiable {
    let id = UUID()
    let directions: Directions
    /// How long Apple thinks it takes, at 9 to 10 miles an hour.
    let seconds: Double
    /// "Bike paths and bike lanes. May require walking."
    let notes: String

    private init?(_ route: MKRoute) {
        guard let directions = Directions(route.steps.map { step in
            Directions.Step(words: step.instructions, line: step.polyline.places)
        }) else { return nil }
        self.directions = directions
        seconds = route.expectedTravelTime
        notes = route.advisoryNotices.joined(separator: ". ")
    }

    /// The best one first.
    static func find(to place: MKMapItem) async throws -> [BikeRoute] {
        let request = MKDirections.Request()
        request.source = .forCurrentLocation()
        request.destination = place
        // The routes come back labeled as car routes, but they're for bikes.
        request.transportType = .cycling
        request.requestsAlternateRoutes = true
        return try await MKDirections(request: request).calculate().routes.compactMap { BikeRoute($0) }
    }
}

private extension MKPolyline {
    var places: [Place] {
        UnsafeBufferPointer(start: points(), count: pointCount).map { point in
            Place(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
        }
    }
}

extension CLLocationCoordinate2D {
    init(_ place: Place) {
        self.init(latitude: place.latitude, longitude: place.longitude)
    }
}
