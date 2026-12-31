import RideCore
import SwiftUI

/// A ride that is running: the map, how fast, how far, and how much has really been saved.
struct RideView: View {
    let recorder: RideRecorder
    let guide: RideGuide
    let home: HomeModel
    @State private var isWholeRoute = false

    var body: some View {
        // Looked at again every second, because "Not recording" is about time passing.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let isRecording = recorder.status != .notRecording
            let colors = isRecording ? RideColors.normal : .alarm
            VStack(alignment: .leading, spacing: 24) {
                if guide.follower == nil {
                    words(colors)
                } else if isRecording && recorder.canUseLocation && recorder.problem == nil {
                    TurnSign(guide: guide, isWholeRoute: isWholeRoute).padding(.horizontal, -12)
                } else {
                    // What's wrong with the recording matters more than the next turn.
                    words(colors)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(colors.page, in: .rect(cornerRadius: 14))
                        .padding(.horizontal, -12)
                }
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
                map(isRecording: isRecording, colors)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
            .background(colors.page)
        }
        // Otherwise iOS turns the screen off after a while. The side button still does.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private func map(isRecording: Bool, _ colors: RideColors) -> some View {
        if guide.follower == nil {
            LiveMap(
                recorder: recorder, start: home.here, startHeading: home.heading, isWholeRoute: isWholeRoute,
                isRecording: isRecording, isPaused: recorder.isPaused, colors: colors
            )
        } else {
            GuideMap(recorder: recorder, guide: guide, isWholeRoute: isWholeRoute)
                .overlay(alignment: .bottomTrailing) { if isWholeRoute { endButton.padding(12) } }
        }
    }

    private var endButton: some View {
        Button {
            guide.end()
            isWholeRoute = false
        } label: {
            Text("End directions")
                .font(.custom("FunnelSans-Bold", fixedSize: 18))
                .foregroundStyle(Color(.ink))
                .padding(.horizontal, 18)
                .frame(height: 48)
                .background(Color(.card), in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color(.ink), lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
    }

    private func words(_ colors: RideColors) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.custom("FunnelDisplay-ExtraBold", fixedSize: 28))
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

    private var title: String {
        switch recorder.status {
        case .notRecording: "Not recording"
        case _ where recorder.isPaused: "Paused"
        case .starting: "Starting"
        case .recording: "Recording"
        }
    }

    private func numbers(_ colors: RideColors) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            Group {
                if recorder.status == .notRecording {
                    BigNumber(value: recorder.secondsSinceSave.formatted(), unit: "seconds missing", colors: colors)
                } else if recorder.isPaused {
                    BigNumber(value: recorder.secondsUntilEnd.formatted(), unit: "seconds until it ends", colors: colors)
                } else {
                    BigNumber(value: speed ?? "–", unit: "mph", colors: colors)
                        .accessibilityLabel(speed.map { "\($0) mph" } ?? "No speed")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                if let follower = guide.follower, !follower.isThere, recorder.status != .notRecording {
                    SmallNumber(value: milesText(follower.metersToGo), unit: "miles to go", colors: colors)
                } else {
                    SmallNumber(
                        value: milesText(recorder.savedMeters),
                        unit: recorder.status == .notRecording ? "miles safe" : "miles", colors: colors
                    )
                }
                SmallNumber(
                    value: clockText(seconds: (recorder.coverage?.recorded ?? 0) / 1000), unit: "recorded", colors: colors
                )
            }
            .frame(width: 132, alignment: .leading)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private var speed: String? {
        recorder.speed.map { milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(0))) }
    }
}

/// Not recording turns the whole ride screen orange, under white text.
struct RideColors {
    let page, park, water, roof, roofEdge, road, crossing, ink, inkSoft, stop, stopInk, shield, warn: Color

    static let normal = RideColors(
        page: Color(.page), park: Color(.park), water: Color(.water), roof: Color(.roof), roofEdge: Color(.roofEdge),
        road: Color(.road), crossing: Color(.crossing), ink: Color(.ink), inkSoft: Color(.inkSoft),
        stop: Color(.stop), stopInk: .white, shield: Color(.card), warn: Color(.warn)
    )
    static let alarm = RideColors(
        page: Color(.alarm), park: Color(.alarm), water: Color(.alarm), roof: Color(.alarm),
        roofEdge: Color(.alarm).mix(with: .white, by: 0.15),
        road: Color(.alarm).mix(with: .white, by: 0.22), crossing: Color(.alarm), ink: .white,
        inkSoft: .white, stop: .white, stopInk: Color(.alarm), shield: Color(.alarm), warn: .white
    )
}
