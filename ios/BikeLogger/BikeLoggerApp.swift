import Persistence
import SwiftUI

@main
struct BikeLoggerApp: App {
    private let store = try? RideStore.openAppFile()
    @State private var recorder: RideRecorder?
    @State private var sender: RideSender?

    init() {
        useFunnelInTitles()
        guard let store else { return }
        let recorder = RideRecorder(store: store), sender = RideSender(store: store)
        // Not from a view, because those aren't sure to notice anything while the phone is locked.
        recorder.rideEnded = { Task { await sender.send() } }
        _recorder = State(initialValue: recorder)
        _sender = State(initialValue: sender)
    }

    var body: some Scene {
        WindowGroup {
            if let store, let recorder, let sender {
                MainView(store: store, recorder: recorder, sender: sender)
            } else {
                Text("The ride database didn't open, so nothing can be recorded.")
                    .padding()
            }
        }
    }
}
