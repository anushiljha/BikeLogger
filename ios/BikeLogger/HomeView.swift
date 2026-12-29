import Persistence
import RideCore
import SwiftUI

/// Whether a ride can start, and the button that starts it.
struct HomeView: View {
    let recorder: RideRecorder
    let rides: [PastRide]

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
                Image(systemName: "location.north.fill").rotationEffect(.degrees(90))
            }
            .font(.title2.bold())
            .foregroundStyle(Color(.page))
            .padding(.leading, 28)
            .padding(.trailing, 48)
            .frame(minHeight: 72)
            .background(.primary, in: DirectionSign())
            .overlay(DirectionSign().stroke(Color(.page).opacity(0.55), lineWidth: 2).padding(6))
        }
        .buttonStyle(.plain)
        .disabled(!canStart)
    }
}

/// A road sign that points right.
nonisolated struct DirectionSign: Shape {
    func path(in rect: CGRect) -> Path {
        let shoulder = rect.maxX - rect.height * 0.47
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: shoulder, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: shoulder, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ]
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        for (corner, next) in zip(corners, corners.dropFirst() + corners.prefix(1)) {
            path.addArc(tangent1End: corner, tangent2End: next, radius: 12)
        }
        path.closeSubpath()
        return path
    }
}
