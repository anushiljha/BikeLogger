import Persistence
import SwiftUI

/// Three tabs. A ride takes the whole screen instead, so no tab is tapped by accident, and
/// so does its summary when it ends.
struct MainView: View {
    let store: RideStore
    let recorder: RideRecorder
    let sender: RideSender
    @State private var rides: [PastRide] = []
    @State private var problem: String?
    @AppStorage("appearance") private var appearance = Appearance.system
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if recorder.ride != nil {
                RideView(recorder: recorder)
            } else if let coverage = recorder.coverage {
                NavigationStack {
                    RideSummary(coverage: coverage, gpsCount: recorder.gpsCount)
                        .toolbar {
                            Button("Done") { recorder.summaryClosed() }
                        }
                }
            } else {
                TabView {
                    Tab("Home", systemImage: "house") {
                        HomeView(recorder: recorder, rides: rides)
                    }
                    Tab("Rides", systemImage: "bicycle") {
                        RidesView(rides: rides, problem: problem)
                    }
                    Tab("Settings", systemImage: "gearshape") {
                        SettingsView(recorder: recorder, sender: sender, appearance: $appearance)
                    }
                }
            }
        }
        // Color is kept for when something is wrong.
        .tint(.primary)
        .shareSheet(for: recorder.exportedFile) { recorder.shareSheetClosed() }
        .onChange(of: appearance) { appearance.apply() }
        .onChange(of: scenePhase, initial: true) {
            appearance.apply()
            if scenePhase == .active {
                recorder.appOpened()
                readRides()
                // Any that couldn't go when they ended.
                if recorder.ride == nil {
                    Task { await sender.send() }
                }
            }
        }
        .onChange(of: recorder.ride) { readRides() }
    }

    /// Not during a ride, to spare the battery.
    private func readRides() {
        guard recorder.ride == nil else { return }
        Task {
            do {
                rides = try await store.pastRides()
                problem = nil
            } catch {
                problem = "Couldn't read your rides. \(error.localizedDescription)"
            }
        }
    }
}

#Preview {
    let store = try! RideStore.inMemory()
    MainView(store: store, recorder: RideRecorder(store: store), sender: RideSender(store: store))
}
