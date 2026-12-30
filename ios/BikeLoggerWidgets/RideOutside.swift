import ActivityKit
import RideCore
import SwiftUI
import WidgetKit

/// The ride's card on the Lock Screen, and its place in the Dynamic Island.
struct RideOutside: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivity.self) { context in
            RideCard(ride: RideNow(context))
        } dynamicIsland: { context in
            let ride = RideNow(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    if ride.isRecording {
                        VStack {
                            Text("\(ride.speed), \(ride.miles)").font(.title2.weight(.semibold))
                            LastSaved(time: ride.lastSaved).multilineTextAlignment(.center)
                        }
                        .monospacedDigit()
                    } else {
                        Text("Not recording").font(.title2.weight(.semibold))
                    }
                }
            } compactLeading: {
                if ride.isRecording {
                    Text(ride.speed).monospacedDigit()
                } else {
                    warning
                }
            } compactTrailing: {
                Text(ride.isRecording ? ride.recorded : "Stopped").monospacedDigit()
            } minimal: {
                if ride.isRecording {
                    Image(systemName: "bicycle")
                } else {
                    warning
                }
            }
        }
    }

    private var warning: some View {
        Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel("Not recording")
    }
}

/// What the card can say for sure. A stale one comes from an app that has stopped, so its
/// numbers prove nothing.
private struct RideNow {
    let isRecording: Bool
    /// "14", or nil without a recent GPS fix.
    let mph: String?
    /// "2.9 miles".
    let miles: String
    /// "13:40".
    let recorded: String
    let lastSaved: Date
    let map: NearbyMap?

    init(_ context: ActivityViewContext<RideActivity>) {
        let state = context.state
        isRecording = state.isRecording && !context.isStale
        mph = state.speed.map {
            milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(0)))
        }
        miles = "\((state.meters / 1609.344).formatted(.number.precision(.fractionLength(1)))) miles"
        recorded = clockText(seconds: state.recorded)
        lastSaved = state.lastSaved
        map = state.map.isEmpty ? nil : NearbyMap(packed: [UInt8](state.map))
    }

    var speed: String { mph.map { "\($0) mph" } ?? "No speed" }
}

/// "Last saved 0:03 ago". iOS counts it, so it goes on when the app has died, and that is
/// the point: it's the only thing on the card that can't get stuck. On a dimmed screen iOS
/// counts in minutes and gets them wrong, so there it's the time of day.
private struct LastSaved: View {
    @Environment(\.isLuminanceReduced) private var isDimmed
    let time: Date

    var body: some View {
        if isDimmed {
            Text("Last saved at \(time.formatted(date: .omitted, time: .shortened))")
        } else {
            Text("Last saved \(time, style: .timer) ago")
        }
    }
}

private struct RideCard: View {
    let ride: RideNow

    var body: some View {
        Group {
            if ride.isRecording {
                numbers
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(alignment: .trailing) {
                        if let map = ride.map { RideMap(map: map) }
                    }
                    .background(Color(.page))
            } else {
                notRecording
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(Color(.alarm))
            }
        }
        .frame(height: NearbyMap.height)
        // A new state every few seconds is no reason to animate.
        .transaction { $0.animation = nil }
        // Larger text wouldn't fit the height iOS gives it.
        .dynamicTypeSize(.large)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(ride.mph ?? "–")
                    .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 96))
                    .tracking(-3)
                    .accessibilityLabel(ride.mph ?? "No speed")
                Text("mph")
                    .font(.custom("FunnelSans-SemiBold", fixedSize: 18))
                    .foregroundStyle(Color(.inkSoft))
            }
            // The digits are shorter than the line iOS sets them on.
            .frame(height: 72)
            Text("\(ride.miles), \(ride.recorded)")
                .font(.custom("FunnelSans-Bold", fixedSize: 22))
                .padding(.top, 8)
            LastSaved(time: ride.lastSaved)
                .font(.custom("FunnelSans-SemiBold", fixedSize: 15))
                .foregroundStyle(Color(.inkSoft))
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(Color(.ink))
        .frame(width: 184, alignment: .leading)
        .padding(.leading, 24)
    }

    private var notRecording: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Not recording")
                .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 28))
            Text("When it’s safe to stop, open BikeLogger. This ride carries on.")
                .font(.custom("FunnelSans-SemiBold", fixedSize: 18))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }
}
