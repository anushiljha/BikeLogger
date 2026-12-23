import Persistence
import RideCore
import SwiftUI

/// The one screen: a ride that is running, or a summary of the last one.
struct RideView: View {
    let recorder: RideRecorder
    @State private var confirmingStop = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Redrawn every second, because "Not recording" is about time passing.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(spacing: 24) {
                Spacer()
                clock
                if recorder.ride != nil {
                    live
                } else if let coverage = recorder.coverage {
                    summary(of: coverage)
                }
                Spacer()
                if let problem = recorder.problem {
                    Text(problem).foregroundStyle(.red)
                }
                if recorder.locationIsOff {
                    Text("Location is off, so a ride can't be recorded. Turn it on in Settings.")
                        .foregroundStyle(.red)
                }
                buttons
            }
            .multilineTextAlignment(.center)
            .padding()
        }
        .confirmationDialog("Stop this ride?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop ride", role: .destructive) { recorder.stop() }
        }
        .shareSheet(for: recorder.exportedFile) { recorder.shareSheetClosed() }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { recorder.appOpened() }
        }
    }

    /// The time really saved, so it moves when a save does: every 5 seconds.
    private var clock: some View {
        VStack(spacing: 8) {
            Text(clockText(seconds: (recorder.coverage?.recorded ?? 0) / 1000))
                .font(.system(size: 72, weight: .semibold, design: .rounded))
                .monospacedDigit()
            switch recorder.status {
            case .starting: Text("Starting").foregroundStyle(.secondary)
            case .recording: Text("Recording").foregroundStyle(.green)
            case .notRecording:
                Text("Not recording").foregroundStyle(recorder.ride == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
        }
        .font(.title2)
    }

    private var live: some View {
        VStack(spacing: 8) {
            Text(recorder.speed.map { "\(($0 * 2.23694).formatted(.number.precision(.fractionLength(0)))) mph" } ?? "No speed yet")
                .font(.title)
                .monospacedDigit()
            Text("GPS fixes: \(recorder.gpsCount)")
                .foregroundStyle(.secondary)
        }
    }

    private func summary(of coverage: RideCoverage) -> some View {
        let share = Double(coverage.recorded) / Double(max(coverage.length, 1))
        return VStack(spacing: 8) {
            Text("Recorded \(clockText(seconds: coverage.recorded / 1000)) of \(clockText(seconds: coverage.length / 1000)) (\(share.formatted(.percent.precision(.fractionLength(1)))))")
            Text(coverage.gaps.isEmpty
                ? "No gaps"
                : "Gaps: \(coverage.gaps.count), longest \((Double(coverage.longestGap) / 1000).formatted(.number.precision(.fractionLength(1)))) s")
            Text("GPS fixes: \(recorder.gpsCount)")
        }
    }

    private var buttons: some View {
        VStack(spacing: 16) {
            if recorder.ride == nil {
                Button(recorder.isExporting ? "Preparing the file" : "Export rides") {
                    Task { await recorder.exportRides() }
                }
                .buttonStyle(.bordered)
                .disabled(recorder.isExporting)
                // A new ride can't be saved until the copy is finished.
                Button("Start ride") { recorder.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!recorder.canUseLocation || recorder.isExporting)
            } else {
                Button("Stop ride") { confirmingStop = true }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
        }
        .controlSize(.extraLarge)
    }
}

#Preview {
    RideView(recorder: RideRecorder(store: try! .inMemory()))
}
