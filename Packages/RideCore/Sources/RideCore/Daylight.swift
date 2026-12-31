import Foundation

/// Whether the sun is up, and until when. It's worked out on the phone, the way the US weather agency
/// NOAA does it, so nobody is asked for the weather at your place.
public struct Daylight: Equatable, Sendable {
    public let isLight: Bool
    public let end: Date

    /// Nil where the sun doesn't rise or set in the next days, far up north.
    public init?(at place: Place, now: Date) {
        let today = (now.timeIntervalSince1970 / 86400).rounded(.down) * 86400
        let changes = (-1...2).flatMap { day in
            [true, false].compactMap { isSunrise in
                sunCrossing(isSunrise, at: place, day: today + Double(day) * 86400).map { (time: $0, isSunrise: isSunrise) }
            }
        }
        guard let next = changes.filter({ $0.time > now.timeIntervalSince1970 }).min(by: { $0.time < $1.time }) else { return nil }
        isLight = !next.isSunrise
        end = Date(timeIntervalSince1970: next.time)
    }
}

/// When the top of the sun is on the horizon on the day that starts at `day`, in seconds since 1970.
/// `day` is midnight in London, and in between the time zones the sunset can be on the next one.
private func sunCrossing(_ isSunrise: Bool, at place: Place, day: Double) -> Double? {
    // The sun moves on during the day, so the first answer only says where to look.
    var time = day + 43200
    for _ in 1...3 {
        let sun = Sun(at: time)
        let latitude = place.latitude * .pi / 180
        // Air bends the light, and the sun is a disk, so it can be seen until it's this far down.
        let angle = cos(90.833 * .pi / 180) / (cos(latitude) * cos(sun.declination)) - tan(latitude) * tan(sun.declination)
        guard abs(angle) <= 1 else { return nil }
        let half = acos(angle) * 180 / .pi * 240
        let noon = day + 43200 - place.longitude * 240 - sun.minutesEarly * 60
        time = isSunrise ? noon - half : noon + half
    }
    return time
}

/// Where the sun is in the sky, in radians, and how much earlier than noon it's at its highest.
private struct Sun {
    let declination, minutesEarly: Double

    init(at time: Double) {
        func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
        // In centuries since 2000.
        let t = (time / 86400 + 2_440_587.5 - 2_451_545) / 36525
        let long = radians(280.46646 + t * (36000.76983 + 0.0003032 * t))
        let around = radians(357.52911 + t * (35999.05029 - 0.0001537 * t))
        let oval = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let ahead = sin(around) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * around) * (0.019993 - 0.000101 * t) + sin(3 * around) * 0.000289
        let moon = radians(125.04 - 1934.136 * t)
        let seen = long + radians(ahead - 0.00569 - 0.00478 * sin(moon))
        let tilt = radians(23.4392911 - t * (0.0130042 + t * (0.00000016 - t * 0.000000504)) + 0.00256 * cos(moon))
        declination = asin(sin(tilt) * sin(seen))
        let y = pow(tan(tilt / 2), 2)
        let early = y * sin(2 * long) - 2 * oval * sin(around) + 4 * oval * y * sin(around) * cos(2 * long)
            - y * y / 2 * sin(4 * long) - 1.25 * oval * oval * sin(2 * around)
        minutesEarly = 4 * early * 180 / .pi
    }
}
