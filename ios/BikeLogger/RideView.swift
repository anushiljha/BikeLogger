import RideCore
import SwiftUI

/// A ride that is running: the map, how fast, how far, and how much has really been saved.
struct RideView: View {
    let recorder: RideRecorder
    @State private var isWholeRoute = false

    var body: some View {
        // Looked at again every second, because "Not recording" is about time passing.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let isRecording = recorder.status != .notRecording
            let colors = isRecording ? RideColors.normal : .alarm
            VStack(alignment: .leading, spacing: 24) {
                words(colors)
                Spacer()
                numbers(colors)
                HStack {
                    StopButton(colors: colors) { recorder.stop() }
                    Spacer()
                    WholeRouteButton(route: recorder.track.route, colors: colors, isWholeRoute: $isWholeRoute)
                }
            }
            .foregroundStyle(colors.ink)
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LiveMap(
                    recorder: recorder, isWholeRoute: isWholeRoute,
                    isRecording: isRecording, isPaused: recorder.isPaused, colors: colors
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
            }
            .background(colors.page)
        }
        // Otherwise iOS turns the screen off after a while. The side button still does.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func words(_ colors: RideColors) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                switch recorder.status {
                case .starting: Text("Starting")
                case .recording: Text(recorder.isPaused ? "Paused" : "Recording")
                case .notRecording: Text("Not recording")
                }
            }
            .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 28))
            Group {
                if recorder.status == .notRecording {
                    Text("When it’s safe to stop, close the app and open it again. This ride carries on.")
                } else if recorder.isPaused {
                    Text("Ride on and it carries on by itself.").foregroundStyle(colors.inkSoft)
                }
                if !recorder.canUseLocation {
                    Text("Location is off, so a ride can't be recorded. Allow it for BikeLogger in the iPhone's Settings app.")
                        .foregroundStyle(colors.warn)
                }
                if let problem = recorder.problem {
                    Text(problem).foregroundStyle(colors.warn)
                }
            }
            .font(.custom("FunnelSans-SemiBold", fixedSize: 18))
        }
    }

    private func numbers(_ colors: RideColors) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            Group {
                if recorder.status == .notRecording {
                    number(recorder.secondsSinceSave.formatted(), "seconds missing", colors)
                } else if recorder.isPaused {
                    number(recorder.secondsUntilEnd.formatted(), "seconds until it ends", colors)
                } else {
                    number(speed ?? "–", "mph", colors).accessibilityLabel(speed.map { "\($0) mph" } ?? "No speed")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                smallNumber(miles, recorder.status == .notRecording ? "miles safe" : "miles", colors)
                smallNumber(clockText(seconds: (recorder.coverage?.recorded ?? 0) / 1000), "recorded", colors)
            }
            .frame(width: 132, alignment: .leading)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    /// The one to read at a glance.
    private func number(_ value: String, _ unit: String, _ colors: RideColors) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 144))
                .tracking(-4.3)
                .fixedSize(horizontal: false, vertical: true)
                // The digits are shorter than the line iOS sets them on.
                .frame(height: 112)
                .padding(.leading, -6)
            caption(unit, colors)
        }
        .accessibilityElement(children: .combine)
    }

    private func smallNumber(_ value: String, _ unit: String, _ colors: RideColors) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 40))
                .tracking(-0.8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 42)
            caption(unit, colors)
        }
        .accessibilityElement(children: .combine)
    }

    private func caption(_ text: String, _ colors: RideColors) -> some View {
        Text(text)
            .font(.custom("FunnelSans-SemiBold", fixedSize: 18))
            .foregroundStyle(colors.inkSoft)
            .frame(height: 24)
    }

    private var speed: String? {
        recorder.speed.map { milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(0))) }
    }

    private var miles: String {
        (recorder.savedMeters / 1609.344).formatted(.number.precision(.fractionLength(1)))
    }
}

/// Not recording turns the whole ride screen orange, under white text.
struct RideColors {
    let page, road, crossing, ink, inkSoft, stop, stopInk, shield, warn: Color

    static let normal = RideColors(
        page: Color(.page), road: Color(.road), crossing: Color(.crossing), ink: Color(.ink), inkSoft: Color(.inkSoft),
        stop: Color(.stop), stopInk: .white, shield: Color(.card), warn: Color(.warn)
    )
    static let alarm = RideColors(
        page: Color(.alarm), road: Color(.alarm).mix(with: .white, by: 0.22), crossing: Color(.alarm), ink: .white,
        inkSoft: .white, stop: .white, stopInk: Color(.alarm), shield: Color(.alarm), warn: .white
    )
}
