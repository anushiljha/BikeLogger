import RideCore
import SwiftUI

/// A ride that is running.
struct RideView: View {
    let recorder: RideRecorder
    @State private var confirmingStop = false

    var body: some View {
        // Redrawn every second, because "Not recording" is about time passing.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(spacing: 24) {
                Spacer()
                clock
                speed
                Spacer()
                if let problem = recorder.problem {
                    Text(problem).foregroundStyle(Color(.warn))
                }
                if !recorder.canUseLocation {
                    Text("Location is off, so a ride can't be recorded. Allow it for BikeLogger in the iPhone's Settings app.")
                        .foregroundStyle(Color(.warn))
                }
                Button("Stop ride") { confirmingStop = true }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.extraLarge)
            }
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Color(.page))
        .confirmationDialog("Stop this ride?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop ride", role: .destructive) { recorder.stop() }
        }
    }

    /// The time really saved, so it moves when a save does: every 5 seconds.
    private var clock: some View {
        VStack(spacing: 8) {
            Text(clockText(seconds: (recorder.coverage?.recorded ?? 0) / 1000))
                .font(.system(size: 72, weight: .semibold))
                .monospacedDigit()
            switch recorder.status {
            case .starting: Text("Starting").foregroundStyle(.secondary)
            case .recording: Text(recorder.isPaused ? "Paused, ends within a minute" : "Recording")
            case .notRecording: Text("Not recording").bold().foregroundStyle(Color(.warn))
            }
        }
        .font(.title2)
    }

    private var speed: some View {
        VStack(spacing: 8) {
            Text(recorder.speed.map { "\(milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(0)))) mph" } ?? "No speed yet")
                .font(.title)
                .monospacedDigit()
            Text("GPS fixes: \(recorder.gpsCount)")
                .foregroundStyle(.secondary)
        }
    }
}
