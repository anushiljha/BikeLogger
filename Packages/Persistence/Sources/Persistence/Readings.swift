import CoreLocation
import RideCore

/// Readings waiting to be saved. Every time is the sensor's own, in milliseconds since
/// 1970.
public struct Readings: Sendable {
    public var motion: [MotionSample] = []
    public var gps: [GPSPoint] = []
    public var pressure: [PressureSample] = []

    public init() {}
}

public struct MotionSample: Sendable {
    public struct Axes: Sendable {
        public let x, y, z: Double

        public init(x: Double, y: Double, z: Double) {
            self.x = x
            self.y = y
            self.z = z
        }
    }

    public let time: Int
    /// Without gravity, in m/s².
    public let acceleration: Axes
    /// In m/s².
    public let gravity: Axes
    /// In radians per second.
    public let rotation: Axes

    public init(time: Int, acceleration: Axes, gravity: Axes, rotation: Axes) {
        self.time = time
        self.acceleration = acceleration
        self.gravity = gravity
        self.rotation = rotation
    }
}

public struct PressureSample: Sendable {
    public let time: Int
    public let hectopascals: Double

    public init(time: Int, hectopascals: Double) {
        self.time = time
        self.hectopascals = hectopascals
    }
}

/// One GPS fix. Core Location marks a value it doesn't know with a negative number,
/// either in the value or in its accuracy; here it's nil.
public struct GPSPoint: Sendable {
    public let time: Int
    public let latitude, longitude, accuracy: Double
    public let speed, speedAccuracy: Double?
    public let altitude, altitudeAccuracy: Double?
    public let course, courseAccuracy: Double?

    /// Nil when the fix has no usable position.
    public init?(_ fix: CLLocation) {
        guard fix.horizontalAccuracy >= 0 else { return nil }
        time = Int((fix.timestamp.timeIntervalSince1970 * 1000).rounded())
        latitude = fix.coordinate.latitude
        longitude = fix.coordinate.longitude
        accuracy = fix.horizontalAccuracy
        speed = fix.speed >= 0 ? fix.speed : nil
        speedAccuracy = fix.speedAccuracy >= 0 ? fix.speedAccuracy : nil
        altitude = fix.verticalAccuracy > 0 ? fix.altitude : nil
        altitudeAccuracy = fix.verticalAccuracy > 0 ? fix.verticalAccuracy : nil
        course = fix.course >= 0 ? fix.course : nil
        courseAccuracy = fix.courseAccuracy >= 0 ? fix.courseAccuracy : nil
    }
}

extension RideTrack {
    public mutating func add(_ point: GPSPoint) {
        add(
            time: point.time, place: Place(latitude: point.latitude, longitude: point.longitude),
            speed: point.speed, course: point.course
        )
    }
}
