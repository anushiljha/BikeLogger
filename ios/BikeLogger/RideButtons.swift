import RideCore
import SwiftUI

/// An octagon you hold for a second while its edge fills, so a bump or a raindrop can't end
/// the ride.
struct StopButton: View {
    let colors: RideColors
    let stop: () -> Void
    @State private var isHeld = false
    @State private var isAsking = false

    var body: some View {
        HStack(spacing: 12) {
            sign
            Text("Hold\nto stop").font(.custom("FunnelSans-Bold", fixedSize: 18))
        }
        .contentShape(.rect)
        // The finger can slide this far on a rough road.
        .onLongPressGesture(minimumDuration: 1, maximumDistance: 60, perform: stop) { isPressing in
            withAnimation(isPressing ? .linear(duration: 1) : .easeOut(duration: 0.15)) { isHeld = isPressing }
        }
        // VoiceOver can't hold a button, so it asks instead.
        .accessibilityElement()
        .accessibilityLabel("Stop ride")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isAsking = true }
        .confirmationDialog("Stop this ride?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Stop ride", role: .destructive, action: stop)
        }
    }

    private var sign: some View {
        let edge = Octagon(radius: 12).inset(by: 11)
        return ZStack {
            Octagon(radius: 19).inset(by: 2.3).fill(colors.stop)
            edge.stroke(colors.stopInk.opacity(0.35), lineWidth: 2.5)
            edge.trim(from: 0, to: isHeld ? 1 : 0).stroke(colors.stopInk, lineWidth: 4)
            RoundedRectangle(cornerRadius: 4).fill(colors.stopInk).frame(width: 22, height: 22)
        }
        .frame(width: 84, height: 84)
    }
}

/// A route shield with your ride drawn in it. It shows the whole route, and goes back.
struct WholeRouteButton: View {
    let route: [Place]
    let colors: RideColors
    @Binding var isWholeRoute: Bool

    var body: some View {
        Button { isWholeRoute.toggle() } label: {
            HStack(spacing: 12) {
                Text(isWholeRoute ? "Back\nto me" : "Whole\nroute")
                    .font(.custom("FunnelSans-Bold", fixedSize: 18))
                    .multilineTextAlignment(.trailing)
                sign
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isWholeRoute ? "Back to me" : "Whole route")
    }

    private var sign: some View {
        ZStack {
            Shield().fill(colors.shield)
            Shield().stroke(colors.ink, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round))
            if isWholeRoute {
                Arrow().fill(colors.ink).frame(width: 30.8, height: 36.3).offset(y: -5.8)
            } else {
                SmallRoute(route: route)
                    .stroke(colors.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .frame(width: 36, height: 36)
                    .offset(y: -4)
            }
        }
        .frame(width: 84, height: 84)
    }
}

/// The shape of a US route sign, 84 points wide.
private nonisolated struct Shield: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x, y: rect.minY + y) }
        return Path { path in
            path.move(to: point(42, 5))
            path.addCurve(to: point(11, 9), control1: point(33, 12), control2: point(21, 13))
            path.addCurve(to: point(8, 45), control1: point(3, 23), control2: point(4, 35))
            path.addCurve(to: point(42, 80), control1: point(13, 61), control2: point(27, 72))
            path.addCurve(to: point(76, 45), control1: point(57, 72), control2: point(71, 61))
            path.addCurve(to: point(73, 9), control1: point(80, 35), control2: point(81, 23))
            path.addCurve(to: point(42, 5), control1: point(63, 13), control2: point(51, 12))
            path.closeSubpath()
        }
    }
}

/// The ride so far, north up and as large as fits.
private nonisolated struct SmallRoute: Shape {
    let route: [Place]

    func path(in rect: CGRect) -> Path {
        guard let first = route.first, let last = route.last else { return Path() }
        // About 60 places are plenty at this size.
        let places = stride(from: 0, to: route.count, by: route.count / 60 + 1).map { route[$0] } + [last]
        let points = places.map(MapGrid(around: first).point)
        let xs = points.map(\.x), ys = points.map(\.y)
        let left = xs.min()!, right = xs.max()!, bottom = ys.min()!, top = ys.max()!
        let scale = rect.width / max(right - left, top - bottom, 1)
        return Path { path in
            path.addLines(points.map { point in
                CGPoint(
                    x: rect.midX + (point.x - (left + right) / 2) * scale,
                    y: rect.midY - (point.y - (bottom + top) / 2) * scale
                )
            })
        }
    }
}
