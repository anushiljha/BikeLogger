import CoreLocation
import GRDB
import RideCore
import Testing
@testable import Persistence

struct RideStoreTests {
    let store: RideStore
    let ride: Ride

    init() throws {
        store = try RideStore.inMemory()
        ride = try store.startRide(at: 1000, device: "Test", mount: "desk", motionHz: 100, battery: 0.8)
    }

    @Test func onlyOneRideCanBeOpen() throws {
        #expect(throws: DatabaseError.self) {
            try store.startRide(at: 2000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
        }
        #expect(try store.openRide() == ride)

        try store.stop(ride, at: 3000, gaps: [], battery: nil)
        #expect(try store.openRide() == nil)
        _ = try store.startRide(at: 4000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
    }

    @Test func readingsComeBackInOrder() throws {
        try store.save(readings(at: [1010, 1020]), gaps: [], to: ride, battery: nil)
        try store.save(readings(at: [1030]), gaps: [], to: ride, battery: nil)
        #expect(try store.motionTimes(of: ride) == [1010, 1020, 1030])
        #expect(try store.gpsCount(of: ride) == 3)
    }

    /// After the app dies, the ride's miles and route have to come from here.
    @Test func theTrackComesBack() throws {
        try store.save(readings(at: [1010, 1020]), gaps: [], to: ride, battery: nil)
        let track = try store.track(of: ride)
        #expect(track.here == Place(latitude: 10, longitude: 20))
        #expect(track.heading == 90)
        #expect(track.meters == 0)
        #expect(track.route.count == 1)
    }

    /// The splash screen draws the last real ride, not one made to try something out.
    @Test func theLastRouteSkipsShortRides() async throws {
        var long = Readings()
        long.gps = (0..<100).map { GPSPoint(fix(at: 1000 + $0 * 1000, latitude: 10 + Double($0) / 10_000))! }
        try store.save(long, gaps: [], to: ride, battery: nil)
        #expect(try await store.lastRoute(atLeast: 402) == nil)
        try store.stop(ride, at: 101_000, gaps: [], battery: nil)

        let short = try store.startRide(at: 200_000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
        try store.save(readings(at: [200_010, 200_020]), gaps: [], to: short, battery: nil)
        try store.stop(short, at: 201_000, gaps: [], battery: nil)

        let route = try #require(await store.lastRoute(atLeast: 402))
        #expect(route.count == 100)
        #expect(route.first == Place(latitude: 10, longitude: 20))
        #expect(try await store.lastRoute(atLeast: 5000) == nil)
    }

    /// The app can die after you've parked. Without the riding from before, the ride would
    /// count as not set off yet and never end.
    @Test func aReopenedRideCanStillEndByItself() throws {
        try store.save(readings(at: (1...10).map { $0 * 1000 }), gaps: [], to: ride, battery: nil)
        var detector = try store.stopDetector(of: ride)
        for second in 11...190 {
            detector.add(time: second * 1000, speed: 0)
        }
        #expect(detector.state == .ended)
    }

    /// The phone's clock can step back a little. That must not cost the whole save.
    @Test func aRepeatedMillisecondKeepsTheRest() throws {
        try store.save(readings(at: [1010, 1020]), gaps: [], to: ride, battery: nil)
        try store.save(readings(at: [1020, 1030]), gaps: [], to: ride, battery: nil)
        #expect(try store.motionTimes(of: ride) == [1010, 1020, 1030])
    }

    @Test func valuesLandInTheirOwnColumns() throws {
        try store.save(readings(at: [1010]), gaps: [], to: ride, battery: nil)
        try store.writer.read { db in
            let motion = try #require(try Row.fetchOne(db, sql: "SELECT * FROM motion_sample"))
            let columns = [
                "accel_x", "accel_y", "accel_z", "gravity_x", "gravity_y", "gravity_z",
                "rotation_x", "rotation_y", "rotation_z",
            ]
            #expect(columns.map { (motion[$0] as Double) / 10_000 } == [1, 2, 3, 4, 5, 6, 7, 8, 9])

            let gps = try #require(try Row.fetchOne(db, sql: "SELECT * FROM gps_point"))
            #expect(gps["lat"] == 10.0)
            #expect(gps["lon"] == 20.0)
            #expect(gps["accuracy_m"] == 5.0)
            #expect(gps["speed_mps"] == 6.0)
            #expect(gps["speed_accuracy_mps"] == 0.5)
            #expect(gps["altitude_m"] == 250.0)
            #expect(gps["altitude_accuracy_m"] == 3.0)
            #expect(gps["course_deg"] == 90.0)
            #expect(gps["course_accuracy_deg"] == 2.0)

            #expect(try Double.fetchOne(db, sql: "SELECT pressure_hpa FROM pressure_sample") == 990)
        }
    }

    @Test func newRidesStoreMotionAsWholeNumbers() throws {
        try store.save(motion(at: [1010], reading: -9.80665), gaps: [], to: ride, battery: nil)
        let scale = try store.writer.read { try Int.fetchOne($0, sql: "SELECT motion_scale FROM ride") }
        let gravity = try store.writer.read { try Double.fetchOne($0, sql: "SELECT gravity_z FROM motion_sample") }
        #expect(scale == 10_000)
        #expect(gravity == -98_067)
    }

    /// The reason for the whole numbers. SQLite does the packing, so this checks Apple's own.
    @Test func wholeNumbersTakeLessThanHalfTheRoom() throws {
        func size(scale: Int) throws -> Int {
            let store = try RideStore.inMemory()
            let ride = try store.startRide(at: 0, device: "Test", mount: "desk", motionHz: 100, battery: nil)
            try store.writer.write { try $0.execute(sql: "UPDATE ride SET motion_scale = ?", arguments: [scale]) }
            let times = (1...20_000).map { 1_800_000_000_000 + $0 * 10 }
            try store.save(motion(at: times, reading: 2.123456789), gaps: [], to: ride, battery: nil)
            return try store.writer.read { try Int.fetchOne($0, sql: "PRAGMA page_count")! }
        }
        let whole = try size(scale: RideStore.motionScale)
        let asMeasured = try size(scale: 1)
        #expect(whole * 2 < asMeasured)
    }

    /// The app can be updated in the middle of a ride, which then has to carry on as it began.
    @Test func aRideFromBeforeWholeNumbersKeepsItsOwn() throws {
        let old = try DatabaseQueue()
        var firstVersion = DatabaseMigrator()
        firstVersion.registerMigration("v1") { db in try db.execute(sql: Migration1.sql) }
        try firstVersion.migrate(old)
        try old.write { db in
            try db.execute(sql: """
                INSERT INTO ride (start_ms, device, mount, motion_hz) VALUES (1000, 'Test', 'desk', 100);
                INSERT INTO motion_sample VALUES (1, 1010, 1.23456789, 0, 0, 0, 0, 0, 0, 0, 0);
                """)
        }

        let store = try RideStore(old)
        let ride = try #require(try store.openRide())
        try store.save(motion(at: [1020], reading: 9.87654321), gaps: [], to: ride, battery: nil)
        let scale = try store.writer.read { try Int.fetchOne($0, sql: "SELECT motion_scale FROM ride") }
        let saved = try store.writer.read { try Double.fetchAll($0, sql: "SELECT accel_x FROM motion_sample") }
        #expect(scale == 1)
        #expect(saved == [1.23456789, 9.87654321])
    }

    @Test func eventsTellTheRidesStory() throws {
        try store.save(readings(at: [5000]), gaps: [Gap(start: 1000, end: 5000)], to: ride, battery: 0.79)
        try store.resume(ride, at: 9000, battery: nil)
        try store.stop(ride, at: 20_000, gaps: [Gap(start: 5000, end: 20_000)], battery: 0.7)
        let events = try store.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT t_ms, kind, gap_ms, battery FROM ride_event ORDER BY id").map {
                "\($0["t_ms"] as Int) \($0["kind"] as String) \($0["gap_ms"] as Int? ?? 0) \($0["battery"] as Double? ?? -1)"
            }
        }
        #expect(events == [
            "1000 start 0 0.8", "1000 gap 4000 0.79", "9000 resume 0 -1.0", "5000 gap 15000 0.7", "20000 stop 0 0.7",
        ])
    }

    @Test func pastRidesAreNewestFirstWithTheirGaps() async throws {
        try store.save(readings(at: [5000]), gaps: [Gap(start: 1000, end: 5000)], to: ride, battery: nil)
        try store.stop(ride, at: 20_000, gaps: [Gap(start: 5000, end: 20_000)], battery: nil)
        let newer = try recordRide(in: store, at: 30_000)
        _ = try store.startRide(at: 40_000, device: "Test", mount: "desk", motionHz: 100, battery: nil)

        let past = try await store.pastRides()
        #expect(past.map(\.ride) == [newer, ride])
        #expect(past.map(\.gpsCount) == [2, 1])
        #expect(past.first?.coverage.gaps == [])
        #expect(past.last?.coverage == RideCoverage(start: 1000, end: 20_000, readings: [5000]))
    }

    @Test func pastRidesBringTheirRoute() async throws {
        var readings = Readings()
        readings.gps = (0..<10).map { GPSPoint(fix(at: 1000 + $0 * 1000, latitude: 10 + Double($0) / 10_000))! }
        try store.save(readings, gaps: [], to: ride, battery: nil)
        try store.stop(ride, at: 20_000, gaps: [], battery: nil)
        let past = try #require(await store.pastRides().first)
        #expect(past.track == (try store.track(of: ride)))
        #expect(past.track.route.count == 10)
    }

    /// GPS indoors can look like walking for hours after you've parked.
    @Test func aForgottenRideCountsUpToWhereItWouldHaveEnded() async throws {
        var readings = Readings()
        readings.gps = (0..<100).map { GPSPoint(fix(at: 1000 + $0 * 1000, latitude: 10 + Double($0) / 10_000))! }
        try store.save(readings, gaps: [], to: ride, battery: nil)
        let ridden = try store.track(of: ride).meters
        readings.gps = (100..<200).map { GPSPoint(fix(at: 1000 + $0 * 1000, latitude: 10.0099, speed: 0))! }
            + (200..<400).map { GPSPoint(fix(at: 1000 + $0 * 1000, latitude: 10.0099 + Double($0 % 2) / 10_000, speed: 1.5))! }
        try store.save(readings, gaps: [], to: ride, battery: nil)
        try store.stop(ride, at: 500_000, gaps: [], battery: nil)

        let past = try #require(await store.pastRides().first)
        #expect(try store.track(of: ride).meters > past.track.meters)
        // Up to 3 minutes of it still count, the same as when a ride ends by itself.
        #expect(past.track.meters < ridden + 80 * 12)
    }

    @Test func aRideKnownFromBeforeIsNotReadAgain() async throws {
        try store.stop(ride, at: 20_000, gaps: [], battery: nil)
        let known = PastRide(
            ride: ride, coverage: RideCoverage(start: 1000, end: 2000, readings: []), gpsCount: 77, track: RideTrack()
        )
        let newer = try recordRide(in: store, at: 30_000)
        try store.name(ride, "Lake loop")
        let past = try await store.pastRides(known: [known])
        #expect(past.map(\.ride) == [newer, ride])
        #expect(past.map(\.gpsCount) == [2, 77])
        #expect(past.last?.name == "Lake loop")
    }

    /// Clearing a name has to reach the PC too, which keeps the old one until it's told.
    @Test func namesComeAndGo() async throws {
        try store.stop(ride, at: 20_000, gaps: [], battery: nil)
        let other = try recordRide(in: store, at: 30_000)
        #expect(try store.names() == [:])

        try store.name(ride, "Lake loop")
        #expect(try store.names() == [rideFileName(start: 1000): "Lake loop"])
        #expect(try await store.pastRides().map(\.name) == [nil, "Lake loop"])

        try store.name(ride, "")
        try store.name(other, "Zoë’s")
        #expect(try store.names() == [rideFileName(start: 1000): "", rideFileName(start: 30_000): "Zoë’s"])
        #expect(try await store.pastRides().map(\.name) == ["Zoë’s", nil])
    }

    @Test func whatTheGPSDoesNotKnowIsNil() throws {
        let point = try #require(GPSPoint(fix(speed: -1, course: -1, verticalAccuracy: -1)))
        #expect(point.speed == nil)
        #expect(point.course == nil)
        #expect(point.altitude == nil)
        #expect(point.altitudeAccuracy == nil)
        #expect(GPSPoint(fix(horizontalAccuracy: -1)) == nil)
    }

    /// Run on a real file, because a database in memory has no second file to miss rows in.
    @Test func anExportIsOneFileWithEveryRow() async throws {
        let folder = try ExportFolder()
        defer { folder.delete() }
        let store = try RideStore(DatabasePool(path: folder.database.path))
        try recordRide(in: store, at: 1000)

        try await store.export(to: folder.copy)
        #expect(try folder.copies() == ["copy.sqlite"])
        let copy = try DatabaseQueue(path: folder.copy.path)
        for table in tables {
            let original = try rows(of: table, in: store.writer)
            #expect(!original.isEmpty)
            #expect(try rows(of: table, in: copy) == original)
        }
    }

    @Test func aRidesOwnFileHasAllOfItAndNoOtherRide() async throws {
        let folder = try ExportFolder()
        defer { folder.delete() }
        let store = try RideStore(DatabasePool(path: folder.database.path))
        try recordRide(in: store, at: 1000)
        let ride = try recordRide(in: store, at: 2000)
        let open = try store.startRide(at: 3000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
        try store.save(readings(at: [3010]), gaps: [], to: open, battery: nil)
        #expect(try store.wholeRides().map(\.start) == [1000, 2000])

        try await store.export(ride, to: folder.copy)
        #expect(try folder.copies() == ["copy.sqlite"])
        let copy = try DatabaseQueue(path: folder.copy.path)
        for table in tables {
            let id = table == "ride" ? "id" : "ride_id"
            let original = try rows(of: table, in: store.writer).filter { $0[id] == ride.id }
            #expect(!original.isEmpty)
            #expect(try rows(of: table, in: copy) == original)
        }
    }

    // MARK: Room

    /// Three finished rides of 20,000 motion readings, about 700 KB each.
    private func threeLongRides() throws -> [Ride] {
        try store.stop(ride, at: 1001, gaps: [], battery: nil)
        return try [1_000_000, 2_000_000, 3_000_000].map { time in
            let ride = try store.startRide(at: time, device: "Test", mount: "desk", motionHz: 100, battery: nil)
            var all = motion(at: (1...20_000).map { time + $0 * 10 }, reading: 2.123456789)
            let others = readings(at: [time + 10, time + 20])
            (all.gps, all.pressure) = (others.gps, others.pressure)
            try store.save(all, gaps: [Gap(start: time + 200_000, end: time + 205_000)], to: ride, battery: nil)
            try store.stop(ride, at: time + 205_000, gaps: [], battery: nil)
            return ride
        }
    }

    @Test func theOldestRidesMakeRoomFirst() async throws {
        let rides = try threeLongRides()
        let before = try await store.pastRides(), size = try store.size()
        let onPC = Set((rides + [ride]).map { rideFileName(start: $0.start) })
        // Under the limit, nothing goes.
        try await store.dropOldMotion(over: size, onPC: onPC)
        #expect(try store.size() == size)

        try await store.dropOldMotion(over: size * 3 / 4, onPC: onPC)
        #expect(try store.size() <= size * 3 / 4)
        #expect(try rides.map { try store.motionTimes(of: $0).count } == [0, 20_000, 20_000])
        // It can't be sent any more, but everything else is still there.
        #expect(try store.wholeRides() == Array(rides[1...2]))
        #expect(try await store.pastRides() == before)
        #expect(try rows(of: "pressure_sample", in: store.writer).count == 6)
        #expect(try rows(of: "ride_event", in: store.writer).count == 2 + 3 * 3)
    }

    @Test func aRideThatIsNotOnThePCIsNeverTouched() async throws {
        let rides = try threeLongRides()
        try await store.dropOldMotion(over: 0, onPC: [])
        #expect(try store.wholeRides() == [ride] + rides)
        try await store.dropOldMotion(over: 0, onPC: [rideFileName(start: rides[1].start)])
        #expect(try rides.map { try store.motionTimes(of: $0).count } == [20_000, 0, 20_000])
        #expect(try store.wholeRides() == [ride, rides[0], rides[2]])
    }

    @Test func nothingIsDroppedDuringARide() async throws {
        let rides = try threeLongRides()
        let open = try store.startRide(at: 9_000_000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
        let onPC = Set(rides.map { rideFileName(start: $0.start) })
        try await store.dropOldMotion(over: 0, onPC: onPC)
        #expect(try store.wholeRides() == [ride] + rides)
        try store.stop(open, at: 9_000_001, gaps: [], battery: nil)
        try await store.dropOldMotion(over: 0, onPC: onPC)
        #expect(try store.wholeRides() == [ride, open])
    }

    /// Deleting leaves the file as long as it was, so new rides have to go in the same place.
    @Test func newRidesFillTheRoom() async throws {
        let rides = try threeLongRides()
        func pages() throws -> Int { try store.writer.read { try Int.fetchOne($0, sql: "PRAGMA page_count")! } }
        let before = try pages()
        try await store.dropOldMotion(over: 0, onPC: Set(rides.map { rideFileName(start: $0.start) }))
        let new = try store.startRide(at: 9_000_000, device: "Test", mount: "desk", motionHz: 100, battery: nil)
        try store.save(motion(at: (1...20_000).map { 9_000_000 + $0 * 10 }, reading: 2.123456789), gaps: [], to: new, battery: nil)
        #expect(try pages() == before)
    }

    private let tables = ["ride", "gps_point", "motion_sample", "pressure_sample", "ride_event"]

    /// A folder on disk for a database, and another beside it for the copy.
    private struct ExportFolder {
        private let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExportTests-\(UUID().uuidString)")
        private var copyFolder: URL { folder.appendingPathComponent("copies") }
        var database: URL { folder.appendingPathComponent("rides.sqlite") }
        var copy: URL { copyFolder.appendingPathComponent("copy.sqlite") }

        init() throws {
            try FileManager.default.createDirectory(at: copyFolder, withIntermediateDirectories: true)
        }

        func copies() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: copyFolder.path)
        }

        func delete() {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    @discardableResult
    private func recordRide(in store: RideStore, at time: Int) throws -> Ride {
        let ride = try store.startRide(at: time, device: "Test", mount: "desk", motionHz: 100, battery: 0.8)
        try store.save(readings(at: [time + 10, time + 20]), gaps: [], to: ride, battery: nil)
        try store.stop(ride, at: time + 30, gaps: [], battery: nil)
        return ride
    }

    private func rows(of table: String, in database: any DatabaseReader) throws -> [Row] {
        try database.read { db in try Row.fetchAll(db, sql: "SELECT * FROM \(table)") }
    }

    /// Motion alone, with the same number on every axis.
    private func motion(at times: [Int], reading: Double) -> Readings {
        let axes = MotionSample.Axes(x: reading, y: reading, z: reading)
        var readings = Readings()
        readings.motion = times.map { MotionSample(time: $0, acceleration: axes, gravity: axes, rotation: axes) }
        return readings
    }

    private func readings(at times: [Int]) -> Readings {
        var readings = Readings()
        for time in times {
            readings.motion.append(MotionSample(
                time: time,
                acceleration: .init(x: 1, y: 2, z: 3),
                gravity: .init(x: 4, y: 5, z: 6),
                rotation: .init(x: 7, y: 8, z: 9)
            ))
            readings.gps.append(GPSPoint(fix(at: time))!)
            readings.pressure.append(PressureSample(time: time, hectopascals: 990))
        }
        return readings
    }

    private func fix(
        at time: Int = 1000, latitude: Double = 10, speed: Double = 6, course: Double = 90,
        horizontalAccuracy: Double = 5, verticalAccuracy: Double = 3
    ) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: 20),
            altitude: 250, horizontalAccuracy: horizontalAccuracy, verticalAccuracy: verticalAccuracy,
            course: course, courseAccuracy: 2, speed: speed, speedAccuracy: 0.5,
            timestamp: Date(timeIntervalSince1970: Double(time) / 1000)
        )
    }
}
