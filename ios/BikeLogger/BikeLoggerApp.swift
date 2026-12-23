import Persistence
import SwiftUI

@main
struct BikeLoggerApp: App {
    @State private var recorder = (try? RideStore.openAppFile()).map { RideRecorder(store: $0) }

    var body: some Scene {
        WindowGroup {
            if let recorder {
                RideView(recorder: recorder)
            } else {
                Text("The ride database didn't open, so nothing can be recorded.")
                    .padding()
            }
        }
    }
}
