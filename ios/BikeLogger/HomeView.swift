import Persistence
import RideCore
import SwiftUI

/// Whether a ride can start, and the button that starts it.
struct HomeView: View {
    let recorder: RideRecorder
    let rides: [PastRide]
    /// Where the Start ride sign is on the screen. The splash screen folds into it.
    @Binding var startSign: CGRect

    var body: some View {
        // Redrawn every second, because iOS doesn't tell SwiftUI when location is allowed.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(alignment: .leading, spacing: 8) {
                if recorder.isExporting {
                    words("Copying your rides", "You can start when the copy is ready.")
                } else if !recorder.canUseLocation {
                    words("Location is off", "A ride can't be recorded without it. Allow it for BikeLogger in the iPhone's Settings app.")
                } else {
                    words("Ready", thisWeek)
                }
                if let problem = recorder.problem {
                    Text(problem).foregroundStyle(Color(.warn))
                }
                Spacer()
                startButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .background(Color(.page))
    }

    @ViewBuilder private func words(_ title: String, _ line: String) -> some View {
        Text(title).font(.largeTitle.bold())
        Text(line).font(.title3).foregroundStyle(.secondary)
    }

    private var thisWeek: String {
        let recorded = rides
            .filter { Calendar.current.isDate($0.coverage.startDate, equalTo: .now, toGranularity: .weekOfYear) }
            .reduce(0) { $0 + $1.coverage.recorded }
        guard recorded > 0 else { return "No rides yet this week" }
        // "1 hr, 5 min"
        let time = Duration.milliseconds(recorded).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return "\(time) recorded this week"
    }

    private var startButton: some View {
        // A new ride can't be saved until the copy is finished.
        let canStart = recorder.canUseLocation && !recorder.isExporting
        return Button { recorder.start() } label: {
            HStack {
                Text("Start ride")
                Spacer()
                RiderArrow().frame(width: 22, height: 23)
            }
            .font(.title2.bold())
            .foregroundStyle(Color(.page))
            .padding(.leading, 28)
            .padding(.trailing, DirectionSign.arrowMargin)
            .frame(minHeight: 72)
            .background(.primary, in: DirectionSign())
            .overlay(DirectionSign().stroke(Color(.page).opacity(0.55), lineWidth: 2).padding(6))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { startSign = $0 }
        }
        .buttonStyle(.plain)
        .disabled(!canStart)
    }
}

/// A road sign that points right.
nonisolated struct DirectionSign: Shape {
    static let radius = 12.0
    /// From the tip of the sign to the tip of its arrow.
    static let arrowMargin = 48.0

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
