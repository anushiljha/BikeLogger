import Persistence
import SwiftUI

@main
struct BikeLoggerApp: App {
    @State private var recorder: RideRecorder?
    @State private var sender: RideSender?

    init() {
        guard let store = try? RideStore.openAppFile() else { return }
        _recorder = State(initialValue: RideRecorder(store: store))
        _sender = State(initialValue: RideSender(store: store))
    }

    var body: some Scene {
        WindowGroup {
            if let recorder, let sender {
                RideView(recorder: recorder, sender: sender)
            } else {
                Text("The ride database didn't open, so nothing can be recorded.")
                    .padding()
            }
        }
    }
}
