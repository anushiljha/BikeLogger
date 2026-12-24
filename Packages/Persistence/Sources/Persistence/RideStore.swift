import Foundation
import GRDB
import RideCore

public struct Ride: Equatable, Sendable {
    public let id: Int64
    public let start: Int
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
        try writer.read { db in
            try Int.fetchOne(db, sql: "SELECT count(*) FROM gps_point WHERE ride_id = ?", arguments: [ride.id])!
        }
    }

    // MARK: Export

    /// Writes every ride to a new file at `url`. SQLite makes the copy, so it includes the
    /// newest rows, which can still be in a second file beside the database.
    public func export(to url: URL) async throws {
        try await writer.vacuum(into: url.path)
    }

    /// The rides that were stopped, oldest first.
    public func finishedRides() throws -> [Ride] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT id, start_ms FROM ride WHERE end_ms IS NOT NULL ORDER BY start_ms")
                .map { Ride(id: $0["id"], start: $0["start_ms"]) }
        }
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
