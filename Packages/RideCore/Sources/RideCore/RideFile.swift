import Foundation

/// What a ride's own file is called: "BikeLogger-2027-01-05T181502Z.sqlite", after the
/// moment it started, in milliseconds since 1970. The Z means UTC, so a ride keeps its
/// name when the phone changes time zone, and is never sent twice.
public func rideFileName(start: Int) -> String {
    let moment = Date(timeIntervalSince1970: Double(start / 1000))
    return "BikeLogger-\(moment.formatted(.iso8601.timeSeparator(.omitted))).sqlite"
}
