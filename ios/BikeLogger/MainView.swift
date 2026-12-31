import Persistence
import RideCore
import SwiftUI

/// Three tabs. A ride takes the whole screen instead, so no tab is tapped by accident, and
/// so does its summary when it ends.
struct MainView: View {
    let store: RideStore
    let recorder: RideRecorder
    let sender: RideSender
    @State private var rides: [PastRide] = []
    /// How far this week's rides went on new roads.
    @State private var newMeters = 0.0
    @State private var problem: String?
    @State private var splash = SplashScreen.Stage.playing
    @State private var startSign = CGRect.zero
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if recorder.ride != nil {
                RideView(recorder: recorder)
            } else if let ride = recorder.finished {
                RideSummary(ride: ride) { try rename(ride, $0) } done: { recorder.summaryClosed() }
            } else {
                TabView {
                    Tab("Home", systemImage: "house") {
                        HomeView(recorder: recorder, rides: rides, startSign: $startSign)
                    }
                    Tab("Rides", systemImage: "bicycle") {
                        RidesView(rides: rides, newMeters: newMeters, problem: problem) { try rename($0, $1) }
                    }
                    Tab("Settings", systemImage: "gearshape") {
                        SettingsView(recorder: recorder, sender: sender, appearance: $appearance)
                    }
                }
            }
        }
        // Never over a ride, such as one that carries on after a crash.
        .overlay {
            if splash != .over, recorder.ride == nil {
                SplashScreen(store: store, sign: startSign, stage: $splash)
            }
        }
        .statusBarHidden(splash == .playing && recorder.ride == nil)
        // Color is kept for when something is wrong.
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
            readRides()
        }
    }

    /// Not during a ride, to spare the battery.
    private func readRides() {
        guard recorder.ride == nil else { return }
        Task {
            do {
                rides = try await store.pastRides(known: rides)
                problem = nil
                newMeters = await Self.newMetersThisWeek(rides)
            } catch {
                problem = "Couldn't read your rides. \(error.localizedDescription)"
            }
        }
    }

    @concurrent
    private nonisolated static func newMetersThisWeek(_ rides: [PastRide]) async -> Double {
        let rides = Array(rides.filter(\.track.isRealRide).reversed())
        let first = rides.firstIndex(where: \.isThisWeek) ?? rides.count
        return metersOnNewRoads(rides.map(\.track.route), from: first)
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
