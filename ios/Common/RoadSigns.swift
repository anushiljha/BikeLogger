import SwiftUI

// Signs in their real colors, by day and by night. At a scale of 1 they're the size the
// Lock Screen needs.

struct StopSign: View {
    var scale = 1.0
    private static let red = Color(red: 0.706, green: 0.137, blue: 0.165)

    var body: some View {
        Text("STOP")
            .font(.custom("FunnelSans-Bold", fixedSize: 7.6 * scale))
            .foregroundStyle(.white)
            .fixedSize()
            .frame(width: 25.4 * scale, height: 25.4 * scale)
            .background {
                Octagon().stroke(Color(.page), style: StrokeStyle(lineWidth: 3.6 * scale, lineJoin: .round))
                Octagon().fill(Self.red)
                Octagon().inset(by: 2 * scale).stroke(.white, lineWidth: 0.9 * scale)
            }
    }
}

nonisolated struct Octagon: InsettableShape {
    /// How round the corners are.
    var radius = 0.0
    private var inset = 0.0

    init(radius: Double = 0) {
        self.radius = radius
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        // Where a side of a regular octagon starts, as a part of its width.
        let cut = rect.width * 0.293
        let corners = [
            CGPoint(x: rect.maxX - cut, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY + cut),
            CGPoint(x: rect.maxX, y: rect.maxY - cut), CGPoint(x: rect.maxX - cut, y: rect.maxY),
            CGPoint(x: rect.minX + cut, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY - cut),
            CGPoint(x: rect.minX, y: rect.minY + cut), CGPoint(x: rect.minX + cut, y: rect.minY),
        ]
        return Path { path in
            // Clockwise from the top, the way the Stop button's edge fills.
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            for (corner, next) in zip(corners, corners.dropFirst() + corners.prefix(1)) {
                path.addArc(tangent1End: corner, tangent2End: next, radius: radius)
            }
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> Octagon {
        var smaller = self
        smaller.inset += amount
        return smaller
    }
}

struct TrafficLight: View {
    var scale = 1.0

    var body: some View {
        let housing = RoundedRectangle(cornerRadius: 4.3 * scale)
        VStack(spacing: 1.7 * scale) {
            Circle().fill(Color(red: 0.898, green: 0.282, blue: 0.302))
            Circle().fill(Color(red: 0.961, green: 0.722, blue: 0))
            Circle().fill(Color(red: 0.247, green: 0.71, blue: 0.42))
        }
        .frame(width: 6.6 * scale)
        .frame(width: 14.4 * scale, height: 28.8 * scale)
        .background(Color(red: 0.106, green: 0.122, blue: 0.141), in: housing)
        .background { housing.stroke(Color(.page), lineWidth: 3.6 * scale) }
    }
}

/// Four stripes along the road.
nonisolated struct Crossing: Shape {
    var scale = 1.0

    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in [-3.6, -1.2, 1.2, 3.6] {
                path.addRect(CGRect(
                    x: rect.midX + (x - 0.65) * scale, y: rect.midY - 2.9 * scale, width: 1.3 * scale, height: 5.8 * scale
                ))
            }
        }
    }
}

/// You.
nonisolated struct Arrow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([
                CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.midX, y: rect.maxY - 0.212 * rect.height), CGPoint(x: rect.minX, y: rect.maxY),
            ])
            path.closeSubpath()
        }
    }
}
