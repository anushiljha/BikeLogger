import Persistence
import RideCore
import SwiftUI

/// Whether a ride can start, and the button that starts it.
struct HomeView: View {
    let recorder: RideRecorder
    let rides: [PastRide]
    let newRoads: [PastRide.ID: NewRoads]
    /// Where the Start ride sign is on the screen. The splash screen folds into it.
    @Binding var startSign: CGRect

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Every second, because iOS doesn't tell SwiftUI when location is allowed. The map
            // stays out of it, so that it's drawn only when there's a new ride.
            TimelineView(.periodic(from: .now, by: 1)) { _ in words }
            RoadsMap(rides: rides, newRoads: newRoads).padding(.horizontal, -24)
            TimelineView(.periodic(from: .now, by: 1)) { _ in startButton }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .background(Color(.page))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            if recorder.isExporting {
                lines("Copying your rides", "You can start when the copy is ready.")
            } else if !recorder.canUseLocation {
                lines("Location is off", "A ride can't be recorded without it. Allow it for BikeLogger in the iPhone's Settings app.")
            } else if recorder.isFull {
                lines("No room for a new ride", "Too many are only on this phone. Open Settings and tap Sync now, and they go to your PC.")
            } else {
                lines("Ready", milesThisWeek)
                if newMeters > 0 { NewRoadsLine(meters: newMeters) }
            }
            if let problem = recorder.problem {
                Text(problem).font(.reading).foregroundStyle(Color(.warn))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func lines(_ title: String, _ line: String) -> some View {
        Text(title).font(.heading).foregroundStyle(Color(.ink))
        Text(line).font(.reading).foregroundStyle(Color(.inkSoft))
    }

    private var thisWeek: [PastRide] { rides.filter { $0.isThisWeek && $0.track.isRealRide } }

    private var milesThisWeek: String {
        guard !thisWeek.isEmpty else { return "No rides yet this week" }
        return "\(milesText(thisWeek.reduce(0) { $0 + $1.track.meters })) miles this week"
    }

    private var newMeters: Double { thisWeek.reduce(0) { $0 + (newRoads[$1.id]?.meters ?? 0) } }

    private var startButton: some View {
        // A new ride can't be saved until the copy is finished.
        let canStart = recorder.canUseLocation && !recorder.isExporting && !recorder.isFull
        return Button { recorder.start() } label: {
            HStack {
                Text("Start ride")
                Spacer()
                RiderArrow().frame(width: 22, height: 23).foregroundStyle(.white)
            }
            .font(.sign)
            .foregroundStyle(Color(.page))
            .padding(.leading, 28)
            .padding(.trailing, DirectionSign.arrowMargin)
            .frame(minHeight: 72)
            .background {
                DirectionSignPlate()
                PaintedTip()
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { startSign = $0 }
        }
        .buttonStyle(.plain)
        .disabled(!canStart)
    }
}

/// A road sign that points right, without its words.
struct DirectionSignPlate: View {
    var body: some View {
        ZStack {
            DirectionSign().fill(.primary)
            DirectionSign().stroke(Color(.page).opacity(0.55), lineWidth: 2).padding(6)
        }
    }
}

/// The end of the sign with the arrow, in petrol.
private struct PaintedTip: View {
    var body: some View {
        ZStack {
            DirectionSign().fill(Color(.plate))
            DirectionSign().stroke(.white.opacity(0.55), lineWidth: 2).padding(6)
        }
        .mask(alignment: .trailing) { Rectangle().frame(width: DirectionSign.tip) }
    }
}

/// Its shape.
nonisolated struct DirectionSign: Shape {
    static let radius = 12.0
    /// How much of the Start ride sign is petrol.
    static let tip = 92.0
    /// From the tip of the sign to the tip of its arrow.
    static let arrowMargin = 40.0

    /// Clockwise from the top left, with the tip third.
    static func corners(in rect: CGRect) -> [CGPoint] {
        let shoulder = rect.maxX - rect.height * 0.47
        return [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: shoulder, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: shoulder, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ]
    }

    func path(in rect: CGRect) -> Path {
        let corners = Self.corners(in: rect)
        return Path(corners: corners, radii: corners.map { _ in Self.radius })
    }
}

nonisolated extension Path {
    /// A closed shape with round corners.
    init(corners: [CGPoint], radii: [Double]) {
        self.init()
        let first = corners[0], last = corners[corners.count - 1]
        move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
        for (index, corner) in corners.enumerated() {
            addArc(tangent1End: corner, tangent2End: corners[(index + 1) % corners.count], radius: radii[index])
        }
        closeSubpath()
    }
}
