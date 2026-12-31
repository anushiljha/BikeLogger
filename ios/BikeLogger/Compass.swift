import CoreLocation
import RideCore

/// Where you are and which way the phone points, for Home. It has nothing to do with recording,
/// which has its own sensors, and it's only on while Home shows.
final class Compass: NSObject, CLLocationManagerDelegate {
    private(set) var place: Place?
    /// The way the top of the phone points, in degrees clockwise from north. Nil until iOS trusts the compass.
    private(set) var heading: Double?
    var changed: (() -> Void)?
    private var isOn = false
    private let location = CLLocationManager()

    override init() {
        super.init()
        location.delegate = self
        // Enough to know the street, and it hardly uses the battery.
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.distanceFilter = 10
        location.headingFilter = 2
    }

    func start() {
        isOn = true
        // What iOS remembers, so the map is there right away.
        place = location.location.map { Place($0.coordinate) } ?? place
        // True north needs a place too.
        location.startUpdatingLocation()
        location.startUpdatingHeading()
        changed?()
    }

    func stop() {
        isOn = false
        location.stopUpdatingLocation()
        location.stopUpdatingHeading()
    }

    /// Location can be allowed while Home is already showing.
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if isOn { start() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let newest = locations.last, newest.horizontalAccuracy >= 0 else { return }
        place = Place(newest.coordinate)
        changed?()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading new: CLHeading) {
        // Below zero means that iOS doesn't know. Then the map stays as it is.
        guard new.headingAccuracy >= 0, new.trueHeading >= 0 else { return }
        heading = new.trueHeading
        changed?()
    }
}

private extension Place {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}
