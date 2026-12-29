import Persistence
import RideCore
import SwiftUI

/// The one screen: a ride that is running, or a summary of the last one.
struct RideView: View {
    let recorder: RideRecorder
    let sender: RideSender
    @State private var confirmingStop = false
    @State private var askingForAddress = false
    @State private var typedAddress = ""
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
                if recorder.ride == nil {
                    sending
                }
                buttons
            }
            .multilineTextAlignment(.center)
            .padding()
        }
        .confirmationDialog("Stop this ride?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop ride", role: .destructive) {
                recorder.stop()
                sendRides()
            }
        }
        .alert("Your PC's address", isPresented: $askingForAddress) {
            TextField("https://pc.example.ts.net/rides/", text: $typedAddress)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Send") { Task { await sender.send(to: typedAddress) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every ride goes there by itself after you stop it.")
        }
        .shareSheet(for: recorder.exportedFile) { recorder.shareSheetClosed() }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                recorder.appOpened()
                sendRides()
            }
        }
    }

    /// Not during a ride, to spare the battery.
    private func sendRides() {
        guard recorder.ride == nil else { return }
        Task { await sender.send() }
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

    /// Whether the rides are on the PC, and the PC's map on this phone.
    @ViewBuilder private var sending: some View {
        if sender.isSending {
            Text(sender.allSent ? "Getting the map" : "Sending to your PC").foregroundStyle(.secondary)
        } else if let problem = sender.problem {
            Text(problem).foregroundStyle(.orange)
        } else if sender.allSent {
            Text("Every ride is on your PC").foregroundStyle(.green)
            if let problem = sender.mapProblem {
                Text(problem).foregroundStyle(.orange)
            } else if sender.hasLatestMap {
                Text("The map is on this phone").foregroundStyle(.green)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 16) {
            if recorder.ride == nil {
                Button("Send to PC") {
                    // After a problem the address is shown again, in case that's what is wrong.
                    if sender.address == nil || sender.problem != nil {
                        typedAddress = sender.address ?? typedAddress
                        askingForAddress = true
                    } else {
                        sendRides()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(sender.isSending)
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
    let store = try! RideStore.inMemory()
    RideView(recorder: RideRecorder(store: store), sender: RideSender(store: store))
}
