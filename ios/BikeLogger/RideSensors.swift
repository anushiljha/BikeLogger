import CoreLocation
import CoreMotion
import Persistence
import RideCore

/// Turns the phone's sensors on and off, and collects what they report until it's saved.
final class RideSensors: NSObject, CLLocationManagerDelegate {
    static let motionHz = 100

    var readings = Readings()
    private(set) var lastFix: GPSPoint?
    /// Called with each new GPS fix, or a few at once.
    var gotFixes: (([GPSPoint]) -> Void)?

    private let location = CLLocationManager()
    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private var started = 0
    /// With the location updates, this is what keeps the app running while the phone is
    /// locked. It only works if it's made while the app is on screen.
    private var background: CLBackgroundActivitySession?

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.activityType = .fitness
        location.allowsBackgroundLocationUpdates = true
        // Otherwise iOS stops updating a phone that lies still, and then stops the app.
        location.pausesLocationUpdatesAutomatically = false
    }

    var locationPermission: CLAuthorizationStatus { location.authorizationStatus }

    var lastKnownPlace: CLLocationCoordinate2D? { location.location?.coordinate }

    func askForLocation() {
        location.requestWhenInUseAuthorization()
    }

    func start(at time: Int) {
        started = time
        readings = Readings()
        lastFix = nil
        background = CLBackgroundActivitySession()
        location.startUpdatingLocation()
        motion.deviceMotionUpdateInterval = 1 / Double(Self.motionHz)
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            self?.add(data)
        }
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            self?.add(data)
        }
    }

    func stop() {
        location.stopUpdatingLocation()
        motion.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
        background?.invalidate()
        background = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // The first fix can be an old one that iOS had kept.
        let points = locations.compactMap { GPSPoint($0) }.filter { $0.time >= started }
        readings.gps += points
        guard let newest = points.last else { return }
        lastFix = newest
        gotFixes?(points)
    }

    private func add(_ data: CMDeviceMotion) {
        let user = data.userAcceleration, gravity = data.gravity, rotation = data.rotationRate
        readings.motion.append(MotionSample(
            time: time(of: data),
            acceleration: .init(
                x: metersPerSecondSquared(fromG: user.x),
                y: metersPerSecondSquared(fromG: user.y),
                z: metersPerSecondSquared(fromG: user.z)
            ),
            gravity: .init(
                x: metersPerSecondSquared(fromG: gravity.x),
                y: metersPerSecondSquared(fromG: gravity.y),
                z: metersPerSecondSquared(fromG: gravity.z)
            ),
            rotation: .init(x: rotation.x, y: rotation.y, z: rotation.z)
        ))
    }

    private func add(_ data: CMAltitudeData) {
        readings.pressure.append(PressureSample(
            time: time(of: data),
            hectopascals: hectopascals(fromKilopascals: data.pressure.doubleValue)
        ))
    }

    /// Motion sensors count seconds since the phone started. How long ago that was, taken
    /// from now, gives the time of day.
    private func time(of item: CMLogItem) -> Int {
        let age = ProcessInfo.processInfo.systemUptime - item.timestamp
        return Int(((Date.now.timeIntervalSince1970 - age) * 1000).rounded())
    }
}
