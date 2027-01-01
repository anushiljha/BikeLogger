import Observation
import Persistence
import RideCore
import UIKit

/// Sends finished rides to your PC. The PC says which ones it has, so nothing is kept here
/// about what was sent, and a ride that couldn't go is caught the next time. Then it sends
/// what you call them, gets the map if the PC has a new one, and makes room on this phone.
@Observable
final class RideSender {
    /// The PC's address, once it has worked. Nil until then, and nothing is sent by itself.
    private(set) var address = UserDefaults.standard.string(forKey: "pcAddress")
    private(set) var isSending = false
    private(set) var allSent = false
    private(set) var problem: String?
    private(set) var namesProblem: String?
    private(set) var hasLatestMap = false
    private(set) var mapProblem: String?
    private(set) var roomProblem: String?
    /// What the rides take on your PC, in bytes, if it says so.
    private(set) var sizeOnPC: Int?

    /// Something changed while it was sending, such as a name given right after Stop.
    private var isBehind = false
    private let store: RideStore

    init(store: RideStore) {
        self.store = store
    }

    /// Sends every ride the PC doesn't have, to the address in use or to a newly typed one.
    func send(to typed: String? = nil) async {
        guard !isSending else {
            isBehind = true
            return
        }
        guard let typed = typed ?? address else { return }
        guard let pc = RidePC(typed: typed) else {
            problem = "That isn't an https address, such as https://pc.example.ts.net/rides/."
            return
        }
        isSending = true
        isBehind = false
        allSent = false
        problem = nil
        namesProblem = nil
        hasLatestMap = false
        mapProblem = nil
        roomProblem = nil
        let time = BackgroundTime()
        defer {
            time.end()
            isSending = false
            if isBehind { Task { await send() } }
        }
        do {
            let listing = try await pc.listing()
            var there = Set(listing.rides)
            sizeOnPC = listing.size
            address = pc.address.absoluteString
            UserDefaults.standard.set(address, forKey: "pcAddress")
            // Asked again after each one, since another ride can end while this one goes.
            while let ride = try store.wholeRides().first(where: { !there.contains(rideFileName(start: $0.start)) }) {
                let name = rideFileName(start: ride.start)
                try await send(ride, as: name, to: pc)
                there.insert(name)
            }
            allSent = true
            await sendNames(to: pc)
            if let map = listing.map { await getMap(map, from: pc) }
            await makeRoom(onPC: there)
        } catch let found as RidePC.Problem {
            problem = found.sentence
        } catch {
            problem = "Couldn't read the rides on this phone. \(error.localizedDescription)"
        }
    }

    /// The rides are safe by now, so trouble with the names or the map is told apart from
    /// trouble with them.
    private func sendNames(to pc: RidePC) async {
        do {
            let names = try store.names()
            if !names.isEmpty { try await pc.send(names) }
        } catch let found as RidePC.Problem {
            namesProblem = found.sentence
        } catch {
            namesProblem = "Couldn't read the names of your rides. \(error.localizedDescription)"
        }
    }

    private func getMap(_ fingerprint: String, from pc: RidePC) async {
        do {
            if await MapFile.fingerprint() != fingerprint {
                // One can have started meanwhile, and the battery is for recording it.
                guard try store.openRide() == nil else { return }
                let map = try await pc.map(fingerprint)
                // Or during the download. It's reading the old map, and the new one comes after it.
                guard try store.openRide() == nil else { return }
                try MapFile.replace(with: map)
            }
            hasLatestMap = true
        } catch let found as RidePC.Problem {
            mapProblem = found.sentence
        } catch {
            mapProblem = "Couldn't save the map on this phone. \(error.localizedDescription)"
        }
    }

    /// Your PC then has the only copy of that motion, so it's only of rides it has just said it has.
    private func makeRoom(onPC rides: Set<String>) async {
        do {
            try await store.dropOldMotion(over: StorageLimit.rides, onPC: rides)
        } catch {
            roomProblem = "Couldn't make room on this phone. \(error.localizedDescription)"
        }
    }

    private func send(_ ride: Ride, as name: String, to pc: RidePC) async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent("Sending", isDirectory: true)
        // Left by an app that was closed in the middle of one.
        try? files.removeItem(at: folder)
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try await store.export(ride, to: file)
        try await pc.send(file, as: name)
    }
}

/// The few more seconds iOS gives an app that has just left the screen. An app that keeps
/// them past the limit is closed, so they end as soon as the work does.
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Send rides") { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
