import Persistence
import SwiftUI

@main
struct BikeLoggerApp: App {
    private let store = try? RideStore.openAppFile()
    @State private var recorder: RideRecorder?
    @State private var sender: RideSender?

    init() {
        guard let store else { return }
        _recorder = State(initialValue: RideRecorder(store: store))
        _sender = State(initialValue: RideSender(store: store))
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
