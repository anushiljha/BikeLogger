import Foundation
import GRDB
import RideCore

public struct Ride: Equatable, Sendable {
    public let id: Int64
    public let start: Int
}

/// A ride that was stopped, and what was recorded of it.
public struct PastRide: Equatable, Identifiable, Sendable {
    public let ride: Ride
    public let coverage: RideCoverage
    public let gpsCount: Int
    public let track: RideTrack
    /// What you call the route, or nil.
    public fileprivate(set) var name: String?

    public var id: Int64 { ride.id }

    public init(ride: Ride, coverage: RideCoverage, gpsCount: Int, track: RideTrack, name: String? = nil) {
        self.ride = ride
        self.coverage = coverage
        self.gpsCount = gpsCount
        self.track = track
        self.name = name
    }
}

/// The rides on this phone, in one SQLite file. Only this package talks to it. Times are
/// in milliseconds since 1970, and `battery` is nil when the phone doesn't know it.
public struct RideStore: Sendable {
    /// New rides store motion as whole numbers, this many to one m/s² or radian per second.
    /// SQLite keeps those in 2 or 3 bytes each instead of 8. The rounding, 0.00005 at most,
    /// is far below the noise of the sensors themselves.
    static let motionScale = 10_000

    let writer: any DatabaseWriter

    init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: Migration1.sql)
        }
        migrator.registerMigration("v2") { db in
            try db.execute(sql: Migration2.sql)
        }
        migrator.registerMigration("v3") { db in
            try db.execute(sql: Migration3.sql)
        }
        try migrator.migrate(writer)
    }

    /// The app's own database file, in Application Support.
    public static func openAppFile() throws -> RideStore {
        let folder = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return try RideStore(DatabasePool(path: folder.appendingPathComponent("BikeLogger.sqlite").path))
    }

    /// An empty database in memory, for tests and previews.
    public static func inMemory() throws -> RideStore {
        try RideStore(DatabaseQueue())
    }

    // MARK: A ride's life

    public func startRide(
        at time: Int, device: String, mount: String, motionHz: Int, battery: Double?
    ) throws -> Ride {
        try writer.write { db in
            try db.execute(
                sql: "INSERT INTO ride (start_ms, device, mount, motion_hz, motion_scale) VALUES (?, ?, ?, ?, ?)",
                arguments: [time, device, mount, motionHz, Self.motionScale]
            )
            let ride = Ride(id: db.lastInsertedRowID, start: time)
            try addEvent("start", at: time, to: ride, battery: battery, in: db)
            return ride
        }
    }

    /// The ride that was never stopped, if there is one.
    public func openRide() throws -> Ride? {
        try writer.read { db in
            try Row.fetchOne(db, sql: "SELECT id, start_ms FROM ride WHERE end_ms IS NULL")
                .map { Ride(id: $0["id"], start: $0["start_ms"]) }
        }
    }

    public func resume(_ ride: Ride, at time: Int, battery: Double?) throws {
        try writer.write { db in
            try addEvent("resume", at: time, to: ride, battery: battery, in: db)
        }
    }

    public func stop(_ ride: Ride, at time: Int, gaps: [Gap], battery: Double?) throws {
        try writer.write { db in
            try addGaps(gaps, to: ride, battery: battery, in: db)
            try addEvent("stop", at: time, to: ride, battery: battery, in: db)
            try db.execute(sql: "UPDATE ride SET end_ms = ? WHERE id = ?", arguments: [time, ride.id])
        }
    }

    // MARK: Readings

    /// Saves everything or nothing. Two readings can share a millisecond when the phone
    /// corrects its clock; the first one stays.
    public func save(_ readings: Readings, gaps: [Gap], to ride: Ride, battery: Double?) throws {
        try writer.write { db in
            let scale = try Double.fetchOne(
                db, sql: "SELECT motion_scale FROM ride WHERE id = ?", arguments: [ride.id]
            )!
            // A ride that was open during the update carries on unrounded, as it began.
            func stored(_ value: Double) -> Double {
                scale == 1 ? value : (value * scale).rounded()
            }
            let motion = try db.cachedStatement(sql: """
                INSERT OR IGNORE INTO motion_sample VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """)
            for sample in readings.motion {
                try motion.execute(arguments: [
                    ride.id, sample.time,
                    stored(sample.acceleration.x), stored(sample.acceleration.y), stored(sample.acceleration.z),
                    stored(sample.gravity.x), stored(sample.gravity.y), stored(sample.gravity.z),
                    stored(sample.rotation.x), stored(sample.rotation.y), stored(sample.rotation.z),
                ])
            }
            for point in readings.gps {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO gps_point VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    arguments: [
                        ride.id, point.time, point.latitude, point.longitude, point.accuracy,
                        point.speed, point.speedAccuracy, point.altitude, point.altitudeAccuracy,
                        point.course, point.courseAccuracy,
                    ]
                )
            }
            for sample in readings.pressure {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO pressure_sample VALUES (?, ?, ?)",
                    arguments: [ride.id, sample.time, sample.hectopascals]
                )
            }
            try addGaps(gaps, to: ride, battery: battery, in: db)
        }
    }

    /// When each motion reading was taken, oldest first.
    public func motionTimes(of ride: Ride) throws -> [Int] {
        try writer.read { db in
            try Int.fetchAll(
                db, sql: "SELECT t_ms FROM motion_sample WHERE ride_id = ? ORDER BY t_ms", arguments: [ride.id]
            )
        }
    }

    public func gpsCount(of ride: Ride) throws -> Int {
        try writer.read { db in try gpsCount(of: ride, in: db) }
    }

    private func gpsCount(of ride: Ride, in db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT count(*) FROM gps_point WHERE ride_id = ?", arguments: [ride.id])!
    }

    /// The rides that were stopped, newest first. Their gaps were saved as they were found,
    /// which spares reading the motion again: 360,000 rows for an hour. A stopped ride only
    /// ever changes its name, so nothing else is read again for the ones in `known`.
    public func pastRides(known: [PastRide] = []) async throws -> [PastRide] {
        let known = Dictionary(uniqueKeysWithValues: known.map { ($0.id, $0) })
        return try await writer.read { db in
            try Row.fetchAll(
                db, sql: """
                    SELECT id, start_ms, end_ms, nullif(route_name, '') AS name
                    FROM ride WHERE end_ms IS NOT NULL ORDER BY start_ms DESC
                    """
            ).map { row in
                let ride = Ride(id: row["id"], start: row["start_ms"]), name: String? = row["name"]
                if var past = known[ride.id] {
                    past.name = name
                    return past
                }
                let gaps = try Row.fetchAll(
                    db, sql: "SELECT t_ms, gap_ms FROM ride_event WHERE ride_id = ? AND kind = 'gap' ORDER BY t_ms",
                    arguments: [ride.id]
                ).map { gap in
                    let start: Int = gap["t_ms"], length: Int = gap["gap_ms"]
                    return Gap(start: start, end: start + length)
                }
                return PastRide(
                    ride: ride,
                    coverage: RideCoverage(start: ride.start, end: row["end_ms"], gaps: gaps),
                    gpsCount: try gpsCount(of: ride, in: db), track: try track(of: ride.id, isOver: true, in: db),
                    name: name
                )
            }
        }
    }

    /// An empty name clears the one it had. It's stored as empty, not as NULL, because your PC
    /// keeps the old name until it's told about the new one.
    public func name(_ ride: Ride, _ name: String) throws {
        try writer.write { db in
            try db.execute(sql: "UPDATE ride SET route_name = ? WHERE id = ?", arguments: [name, ride.id])
        }
    }

    /// What your PC has to know: the name of every ride that was ever given one, by the ride's
    /// file there. It's empty if the name was cleared.
    public func names() throws -> [String: String] {
        try writer.read { db in
            let rows = try Row.fetchAll(
                db, sql: "SELECT start_ms, route_name FROM ride WHERE end_ms IS NOT NULL AND route_name IS NOT NULL"
            )
            return Dictionary(rows.map { (rideFileName(start: $0["start_ms"]), $0["route_name"]) }) { $1 }
        }
    }

    /// Where the ride has been so far.
    public func track(of ride: Ride) throws -> RideTrack {
        try writer.read { db in try track(of: ride.id, isOver: false, in: db) }
    }

    /// Two old rides hold hours of parking, because Stop was forgotten, and GPS indoors added half
    /// a mile to one. So a ride that's over is read up to where it would have ended by itself.
    private func track(of ride: Int64, isOver: Bool, in db: Database) throws -> RideTrack {
        var track = RideTrack(), detector = StopDetector()
        let rows = try Row.fetchCursor(
            db, sql: "SELECT t_ms, lat, lon, speed_mps, course_deg FROM gps_point WHERE ride_id = ? ORDER BY t_ms",
            arguments: [ride]
        )
        while let row = try rows.next() {
            detector.add(time: row["t_ms"], speed: row["speed_mps"])
            if isOver, detector.state == .ended { break }
            track.add(
                time: row["t_ms"], place: Place(latitude: row["lat"], longitude: row["lon"]),
                speed: row["speed_mps"], course: row["course_deg"]
            )
        }
        return track
    }

    /// The way of the newest finished ride that's at least this long, for the splash screen.
    public func lastRoute(atLeast meters: Double) async throws -> [Place]? {
        try await writer.read { db in
            let rides = try Int64.fetchAll(db, sql: "SELECT id FROM ride WHERE end_ms IS NOT NULL ORDER BY start_ms DESC")
            for ride in rides {
                let track = try track(of: ride, isOver: true, in: db)
                if track.meters >= meters { return track.route }
            }
            return nil
        }
    }

    /// Knows from the ride's saved fixes whether you've set off.
    public func stopDetector(of ride: Ride) throws -> StopDetector {
        try writer.read { db in
            var detector = StopDetector()
            let rows = try Row.fetchCursor(
                db, sql: "SELECT t_ms, speed_mps FROM gps_point WHERE ride_id = ? ORDER BY t_ms", arguments: [ride.id]
            )
            while let row = try rows.next() {
                detector.add(time: row["t_ms"], speed: row["speed_mps"])
            }
            return detector
        }
    }

    // MARK: Export

    /// Writes every ride to a new file at `url`. SQLite makes the copy, so it includes the
    /// newest rows, which can still be in a second file beside the database.
    public func export(to url: URL) async throws {
        try await writer.vacuum(into: url.path)
    }

    /// The rides that were stopped and are whole, oldest first. Only these can be sent. One without
    /// its motion could take the place of a whole one that went missing on your PC.
    public func wholeRides() throws -> [Ride] {
        try writer.read { db in try wholeRides(in: db) }
    }

    private func wholeRides(in db: Database) throws -> [Ride] {
        try Row.fetchAll(
            db, sql: "SELECT id, start_ms FROM ride WHERE end_ms IS NOT NULL AND motion_dropped = 0 ORDER BY start_ms"
        ).map { Ride(id: $0["id"], start: $0["start_ms"]) }
    }

    /// Writes one ride to a new file at `url`, in the same tables. The new file reads from
    /// this database, so a ride that's being recorded can still be saved meanwhile.
    public func export(_ ride: Ride, to url: URL) async throws {
        let copy = try DatabaseQueue(path: url.path)
        try await copy.writeWithoutTransaction { [path = writer.path] db in
            try db.execute(sql: "ATTACH DATABASE ? AS phone", arguments: [path])
            try db.inTransaction {
                try db.execute(sql: Migration1.sql)
                try db.execute(sql: Migration2.sql)
                try db.execute(sql: Migration3.sql)
                try db.execute(sql: "INSERT INTO ride SELECT * FROM phone.ride WHERE id = ?", arguments: [ride.id])
                for table in ["gps_point", "motion_sample", "pressure_sample", "ride_event"] {
                    try db.execute(
                        sql: "INSERT INTO \(table) SELECT * FROM phone.\(table) WHERE ride_id = ?", arguments: [ride.id]
                    )
                }
                return .commit
            }
            try db.execute(sql: "DETACH DATABASE phone")
        }
        try copy.close()
    }

    // MARK: Room

    /// What the rides take, in bytes. Room that dropped motion left behind doesn't count, since
    /// new rides fill it before the file grows.
    public func size() throws -> Int {
        try writer.read { db in try size(in: db) }
    }

    private func size(in db: Database) throws -> Int {
        func number(_ name: String) throws -> Int { try Int.fetchOne(db, sql: "PRAGMA \(name)")! }
        return try (number("page_count") - number("freelist_count")) * number("page_size")
    }

    /// Deletes the motion of the oldest rides until the rest fits in `limit` bytes, but only of
    /// rides whose file is in `onPC`. Where you rode, how fast and how high stays. It's one ride at
    /// a time, and none during a ride, because that has to be saved meanwhile.
    public func dropOldMotion(over limit: Int, onPC: Set<String>) async throws {
        while try await writer.write({ db in
            let isRiding = try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT * FROM ride WHERE end_ms IS NULL)")!
            guard !isRiding, try size(in: db) > limit,
                  let oldest = try wholeRides(in: db).first(where: { onPC.contains(rideFileName(start: $0.start)) })
            else { return false }
            try db.execute(sql: "UPDATE ride SET motion_dropped = 1 WHERE id = ?", arguments: [oldest.id])
            try db.execute(sql: "DELETE FROM motion_sample WHERE ride_id = ?", arguments: [oldest.id])
            return true
        }) {}
    }

    // MARK: Events

    private func addGaps(_ gaps: [Gap], to ride: Ride, battery: Double?, in db: Database) throws {
        for gap in gaps {
            try addEvent("gap", at: gap.start, length: gap.length, to: ride, battery: battery, in: db)
        }
    }

    private func addEvent(
        _ kind: String, at time: Int, length: Int? = nil, to ride: Ride, battery: Double?, in db: Database
    ) throws {
        try db.execute(
            sql: "INSERT INTO ride_event (ride_id, t_ms, kind, gap_ms, battery) VALUES (?, ?, ?, ?, ?)",
            arguments: [ride.id, time, kind, length, battery]
        )
    }
}
