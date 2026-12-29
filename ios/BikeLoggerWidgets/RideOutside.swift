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
                    Text(ride.isRecording ? "\(ride.speed), \(ride.recorded)" : "Not recording")
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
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
    /// "13:40".
    let recorded: String
    let fixes: Int

    init(_ context: ActivityViewContext<RideActivity>) {
        let state = context.state
        isRecording = state.isRecording && !context.isStale
        mph = state.speed.map {
            milesPerHour(fromMetersPerSecond: $0).formatted(.number.precision(.fractionLength(0)))
        }
        recorded = clockText(seconds: state.recorded)
        fixes = state.fixes
    }

    var speed: String { mph.map { "\($0) mph" } ?? "No speed" }
}

private struct RideCard: View {
    let ride: RideNow

    var body: some View {
        Group {
            if ride.isRecording {
                HStack(alignment: .top) {
                    numbers
                    Spacer()
                    counter
                }
                .background(Color(.page))
            } else {
                notRecording.background(Color(.alarm))
            }
        }
        // Larger text wouldn't fit the height iOS gives it.
        .dynamicTypeSize(.large)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(ride.mph ?? "–")
                    .font(.system(size: 104, weight: .heavy))
                    .accessibilityLabel(ride.mph ?? "No speed")
                Text("mph")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(.inkSoft))
            }
            // The digits are shorter than the line iOS sets them on.
            .frame(height: 80)
            Text("\(ride.recorded) recorded")
                .font(.system(size: 22, weight: .bold))
        }
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(Color(.ink))
        .padding(.leading, 24)
        .frame(height: 160)
    }

    /// In the map's place, until it's known how often iOS draws the card.
    private var counter: some View {
        VStack(alignment: .trailing) {
            Text("\(ride.fixes)")
                .font(.system(size: 40, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color(.ink))
            Text("GPS fixes")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(.inkSoft))
        }
        .padding(.trailing, 24)
        .frame(height: 160)
    }

    private var notRecording: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Not recording")
                .font(.system(size: 28, weight: .heavy))
            Text("When it’s safe to stop, open BikeLogger. This ride carries on.")
                .font(.system(size: 18, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
    }
}
