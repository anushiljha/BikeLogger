import CoreLocation
import Observation
import Persistence
import RideCore
import UIKit

/// Runs a ride: turns the sensors on, saves what they collected every 5 seconds, and
/// knows how much of the ride has really been saved.
@Observable
final class RideRecorder {
    /// The ride being recorded, if any.
    private(set) var ride: Ride?
    /// The ride that was just stopped, until its summary is closed.
    private(set) var finished: PastRide?
    /// What has been saved of this ride.
    private(set) var coverage: RideCoverage?
    private(set) var gpsCount = 0
    /// Where this ride has been, up to the newest fix.
    private(set) var track = RideTrack()
    /// How much of it has been saved. Like the recorded time, it moves when a save does.
    private(set) var savedMeters = 0.0
    private(set) var problem: String?
    private(set) var isExporting = false
    private(set) var exportProblem: String?
    /// What the rides take on this phone, in bytes.
    private(set) var size = 0
    /// The copy of the rides that the share sheet is showing.
    private(set) var exportedFile: URL?
    /// Called after every ride, also when it ended by itself with the phone locked.
    var rideEnded: (() -> Void)?

    private var stopDetector = StopDetector()
    private var sensorsStarted = 0
    private var lastRedraw = 0
    private var saving: Task<Void, Never>?
    private let store: RideStore
    private let sensors = RideSensors()
    private let alert = RecordingAlert()
    private let lockScreen = LockScreen()

    init(store: RideStore) {
        self.store = store
        UIDevice.current.isBatteryMonitoringEnabled = true
        sensors.gotFixes = { [weak self] points in
            guard let self else { return }
            for point in points {
                track.add(point)
                stopDetector.add(time: point.time, speed: point.speed)
            }
            updateLockScreen(justSaved: false)
            if stopDetector.state == .ended {
                stop(byItself: true)
            }
        }
    }

    var status: RideStatus {
        guard ride != nil, let coverage else { return .notRecording }
        return rideStatus(now: now, sensorsStarted: sensorsStarted, lastSaved: coverage.end)
    }

    /// You've been stopped for 2 minutes. Everything is still recorded, and riding on cancels it.
    var isPaused: Bool { stopDetector.state == .paused }

    /// For a paused ride.
    var secondsUntilEnd: Int { max(0, (stopDetector.end ?? now) - now) / 1000 }

    var secondsSinceSave: Int { (now - (coverage?.end ?? now)) / 1000 }

    /// In m/s, or nil when the last fix is too old to trust.
    var speed: Double? {
        guard let fix = sensors.lastFix, now - fix.time <= 5000 else { return nil }
        return fix.speed
    }

    var canUseLocation: Bool { sensors.locationPermission == .authorizedWhenInUse }

    /// A new ride can't be saved until the copy is finished.
    var canStart: Bool { canUseLocation && !isExporting && !isFull }

    /// What iOS remembers, without turning GPS on.
    var lastKnownPlace: CLLocationCoordinate2D? { sensors.lastKnownPlace }

    /// So many rides are waiting to go to your PC that a new one can't start.
    var isFull: Bool { size > StorageLimit.unsent }

    var canExport: Bool { size <= StorageLimit.export }

    /// Not during a ride, which is never cut short for room.
    func measureRides() {
        guard ride == nil, let measured = try? store.size() else { return }
        size = measured
    }

    /// Called whenever the app comes on screen. A ride that is still open in the database
    /// but not running here was cut off, so it carries on.
    func appOpened() {
        sensors.askForLocation()
        guard ride == nil else { return }
        attempt("pick up the last ride") {
            guard let open = try store.openRide() else { return }
            let times = try store.motionTimes(of: open)
            let soFar = RideCoverage(start: open.start, end: times.last ?? open.start, readings: times)
            let gpsSoFar = try store.gpsCount(of: open)
            let trackSoFar = try store.track(of: open)
            let detectorSoFar = try store.stopDetector(of: open)
            try store.resume(open, at: now, battery: battery)
            record(open, coverage: soFar, gpsCount: gpsSoFar, track: trackSoFar, stopDetector: detectorSoFar)
        }
    }

    func start() {
        attempt("start the ride") {
            let time = now
            let ride = try store.startRide(
                at: time, device: "iPhone 17 Pro", mount: "handlebar",
                motionHz: RideSensors.motionHz, battery: battery
            )
            record(
                ride, coverage: RideCoverage(start: time, end: time, readings: []), gpsCount: 0, track: RideTrack(),
                stopDetector: StopDetector()
            )
            alert.askPermission()
        }
    }

    /// If anything can't be saved, the ride stays open and nothing is thrown away.
    func stop(byItself: Bool = false) {
        attempt("stop the ride") {
            guard let ride, var whole = coverage else { return }
            whole = try saveReadings(to: ride, after: whole)
            let gapsSaved = whole.gaps.count
            let time = now
            whole.advance(to: time)
            try store.stop(
                ride, at: time, gaps: Array(whole.gaps.dropFirst(gapsSaved)), battery: battery
            )
            saving?.cancel()
            sensors.stop()
            alert.cancel()
            if byItself { alert.rideEnded() }
            lockScreen.end()
            finished = PastRide(ride: ride, coverage: whole, gpsCount: gpsCount, track: track)
            coverage = nil
            self.ride = nil
            rideEnded?()
        }
    }

    /// Copies every ride into one file and opens the share sheet with it.
    func exportRides() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
        // "BikeLogger-2027-01-05.sqlite"
        let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let file = folder.appendingPathComponent("BikeLogger-\(day).sqlite")
        do {
            // The last copy goes now, not when its share sheet closed, since the app it was
            // sent to may still have been reading it.
            try? files.removeItem(at: folder)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try await store.export(to: file)
            exportedFile = file
            exportProblem = nil
        } catch {
            exportProblem = "Couldn't export the rides. \(error.localizedDescription)"
        }
    }

    func summaryClosed() {
        finished = nil
    }

    func shareSheetClosed() {
        exportedFile = nil
    }

    private func record(
        _ ride: Ride, coverage: RideCoverage, gpsCount: Int, track: RideTrack, stopDetector: StopDetector
    ) {
        self.ride = ride
        finished = nil
        self.coverage = coverage
        self.gpsCount = gpsCount
        self.track = track
        savedMeters = track.meters
        self.stopDetector = stopDetector
        sensorsStarted = now
        sensors.start(at: sensorsStarted)
        // A resumed ride can still have the alert that said it stopped.
        alert.cancel()
        alert.pushBack()
        lockScreen.begin()
        redrawLockScreen()
        saving = Task { [weak self] in
            while (try? await Task.sleep(for: .seconds(5))) != nil {
                self?.saveSoFar()
            }
        }
    }

    private func saveSoFar() {
        attempt("save the last readings") {
            guard let ride, let coverage else { return }
            // Only new motion readings count, the same proof the clock goes by.
            if try saveReadings(to: ride, after: coverage).end > coverage.end {
                alert.pushBack()
            }
        }
        // Also when nothing was saved, since that's when it has to say so.
        updateLockScreen(justSaved: true)
    }

    private func updateLockScreen(justSaved: Bool) {
        if cardNeedsRedraw(
            millisecondsSinceLast: now - lastRedraw, speed: speed,
            appIsOnScreen: UIApplication.shared.applicationState == .active, justSaved: justSaved
        ) {
            redrawLockScreen()
        }
    }

    private func redrawLockScreen() {
        guard ride != nil, let coverage else { return }
        lastRedraw = now
        lockScreen.show(speed: speed, coverage: coverage, isRecording: status != .notRecording, track: track)
    }

    /// Readings that couldn't be saved stay with the sensors for the next try.
    private func saveReadings(to ride: Ride, after coverage: RideCoverage) throws -> RideCoverage {
        let readings = sensors.readings
        var next = coverage
        for sample in readings.motion {
            next.advance(to: sample.time)
        }
        try store.save(
            readings, gaps: Array(next.gaps.dropFirst(coverage.gaps.count)), to: ride, battery: battery
        )
        sensors.readings = Readings()
        gpsCount += readings.gps.count
        savedMeters = track.meters
        self.coverage = next
        return next
    }

    private func attempt(_ task: String, _ work: () throws -> Void) {
        do {
            try work()
            problem = nil
        } catch {
            problem = "Couldn't \(task). \(error.localizedDescription)"
        }
    }

    private var now: Int { Int(Date.now.timeIntervalSince1970 * 1000) }

    private var battery: Double? {
        let level = Double(UIDevice.current.batteryLevel)
        return level >= 0 ? level : nil
    }
}
