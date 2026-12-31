import Persistence
import RideCore
import SwiftUI

/// Three tabs. A ride takes the whole screen instead, so no tab is tapped by accident, and so does its
/// summary when it ends.
struct MainView: View {
    let store: RideStore
    let recorder: RideRecorder
    let sender: RideSender
    @State private var home = HomeModel()
    @State private var guide = RideGuide()
    @State private var rides: [PastRide] = []
    /// Of every ride but the shortest.
    @State private var newRoads: [PastRide.ID: NewRoads] = [:]
    @State private var problem: String?
    @State private var splash = SplashScreen.Stage.playing
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if recorder.ride == nil, let ride = recorder.finished {
                RideSummary(ride: ride, newRoads: newRoads[ride.id]) { try rename(ride, $0) } done: { recorder.summaryClosed() }
            } else if recorder.ride == nil || home.isLeaving {
                TabView {
                    Tab("Home", systemImage: "house") {
                        HomeView(home: home, recorder: recorder, guide: guide, rides: rides)
                    }
                    Tab("Rides", systemImage: "bicycle") {
                        RidesView(rides: rides, newRoads: newRoads, problem: problem) { try rename($0, $1) }
                    }
                    Tab("Settings", systemImage: "gearshape") {
                        SettingsView(recorder: recorder, sender: sender, home: home, appearance: $appearance)
                    }
                }
                .allowsHitTesting(!home.isLeaving)
            }
            // Over Home while the arrow lands, so that you see the ride begin.
            if recorder.ride != nil {
                RideView(recorder: recorder, guide: guide, home: home).opacity(home.isLeaving && !home.rideShows ? 0 : 1)
            }
        }
        // Never over a ride, such as one that carries on after a crash.
        .overlay {
            if splash != .over, recorder.ride == nil {
                SplashScreen(store: store, sign: home.signFrame, stage: $splash)
            }
        }
        .statusBarHidden(splash == .playing && recorder.ride == nil)
        // Orange is for when something is wrong, and petrol for new roads.
        .tint(.primary)
        .shareSheet(for: recorder.exportedFile) { recorder.shareSheetClosed() }
        .onChange(of: appearance) { appearance.apply() }
        .onChange(of: scenePhase, initial: true) { before, _ in
            appearance.apply()
            // Coming back to the app doesn't play it. While it starts, iOS can say background too.
            if scenePhase == .background, before != .background { splash = .over }
            if scenePhase == .active {
                recorder.appOpened()
                readRides()
                // Any that couldn't go when they ended.
                if recorder.ride == nil {
                    Task { await sender.send() }
                }
            }
        }
        .onChange(of: recorder.ride) {
            splash = .over
            if recorder.ride == nil { guide.end() } else if !home.isLeaving { home.reset() }
            readRides()
        }
        // Sending can end with old motion making room.
        .onChange(of: sender.isSending) {
            recorder.measureRides()
            home.readMap()
        }
    }

    /// Not during a ride, to spare the battery.
    private func readRides() {
        guard recorder.ride == nil else { return }
        recorder.measureRides()
        Task {
            do {
                rides = try await store.pastRides(known: rides)
                problem = nil
                newRoads = await Self.findNewRoads(in: rides)
                home.use(rides, newRoads: newRoads)
            } catch {
                problem = "Couldn't read your rides. \(error.localizedDescription)"
            }
        }
    }

    @concurrent
    private nonisolated static func findNewRoads(in rides: [PastRide]) async -> [PastRide.ID: NewRoads] {
        let rides = Array(rides.filter(\.track.isRealRide).reversed())
        let newRoads = NewRoads.find(in: rides.map { $0.track.split(at: $0.coverage.gaps).ridden })
        return Dictionary(uniqueKeysWithValues: zip(rides, newRoads).map { ride, roads in
            var roads = roads
            // A ride's miles leave out GPS wandering at a stop, so the new ones could be more.
            roads.meters = min(roads.meters, ride.track.meters)
            return (ride.id, roads)
        })
    }

    /// The new name goes to your PC right away, since the ride itself is there already.
    private func rename(_ ride: PastRide, _ name: String) throws {
        try store.name(ride.ride, name)
        readRides()
        Task { await sender.send() }
    }
}

#Preview {
    let store = try! RideStore.inMemory()
    MainView(store: store, recorder: RideRecorder(store: store), sender: RideSender(store: store))
}
