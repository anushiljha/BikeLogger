import RideCore
import SwiftUI

/// The streets within 150 m of you, with the way you came and the signs beside the road.
struct RideMap: View {
    let map: NearbyMap

    var body: some View {
        ZStack {
            ZStack {
                lines(.path, width: 6, color: Color(.road))
                lines(.street, width: 10, color: Color(.road))
                signs(.crossing) { Crossing().fill(Color(.crossing)).rotationEffect(.degrees($0.angle)) }
                lines(.route, width: 6.5, color: Color(.ink))
            }
            // The map ends by fading out, not at a hard edge.
            .mask {
                RadialGradient(
                    stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                    center: UnitPoint(x: NearbyMap.you.x / NearbyMap.width, y: NearbyMap.you.y / NearbyMap.height),
                    startRadius: 0, endRadius: NearbyMap.radius
                )
            }
            signs(.stop) { _ in StopSign() }
            signs(.light) { _ in TrafficLight() }
            Arrow()
                .fill(Color(.ink))
                .background { Arrow().stroke(Color(.page), style: StrokeStyle(lineWidth: 5.6, lineJoin: .round)) }
                .frame(width: 22.4, height: 26.4)
                // The point it turns around is a little below the middle of its shape.
                .position(x: NearbyMap.you.x, y: NearbyMap.you.y - 2)
        }
        .frame(width: NearbyMap.width, height: NearbyMap.height)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("The streets within 150 meters")
    }

    private func lines(_ kind: NearbyMap.Line.Kind, width: Double, color: Color) -> some View {
        Path { path in
            for line in map.lines where line.kind == kind {
                path.addLines(line.points.map { CGPoint(x: $0.x, y: $0.y) })
            }
        }
        .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func signs(
        _ kind: MapSquare.Sign.Kind, @ViewBuilder drawing: @escaping (NearbyMap.Sign) -> some View
    ) -> some View {
        let signs = map.signs.filter { $0.kind == kind }
        return ForEach(signs.indices, id: \.self) { index in
            drawing(signs[index]).position(x: signs[index].point.x, y: signs[index].point.y)
        }
    }
}

// MARK: Signs, in their real colors by day and by night

private struct StopSign: View {
    private static let red = Color(red: 0.706, green: 0.137, blue: 0.165)

    var body: some View {
        Text("STOP")
            .font(.custom("FunnelSans-Bold", fixedSize: 7.6))
            .foregroundStyle(.white)
            .fixedSize()
            .frame(width: 25.4, height: 25.4)
            .background {
                Octagon().stroke(Color(.page), style: StrokeStyle(lineWidth: 3.6, lineJoin: .round))
                Octagon().fill(Self.red)
                Octagon().inset(by: 2).stroke(.white, lineWidth: 0.9)
            }
    }
}

private nonisolated struct Octagon: InsettableShape {
    var inset = 0.0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        // Where a side of a regular octagon starts, as a part of its width.
        let corner = rect.width * 0.293
        return Path { path in
            path.addLines([
                CGPoint(x: rect.minX + corner, y: rect.minY), CGPoint(x: rect.maxX - corner, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY + corner), CGPoint(x: rect.maxX, y: rect.maxY - corner),
                CGPoint(x: rect.maxX - corner, y: rect.maxY), CGPoint(x: rect.minX + corner, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY - corner), CGPoint(x: rect.minX, y: rect.minY + corner),
            ])
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> Octagon {
        Octagon(inset: inset + amount)
    }
}

private struct TrafficLight: View {
    var body: some View {
        VStack(spacing: 1.7) {
            Circle().fill(Color(red: 0.898, green: 0.282, blue: 0.302))
            Circle().fill(Color(red: 0.961, green: 0.722, blue: 0))
            Circle().fill(Color(red: 0.247, green: 0.71, blue: 0.42))
        }
        .frame(width: 6.6)
        .frame(width: 14.4, height: 28.8)
        .background(Color(red: 0.106, green: 0.122, blue: 0.141), in: .rect(cornerRadius: 4.3))
        .background { RoundedRectangle(cornerRadius: 4.3).stroke(Color(.page), lineWidth: 3.6) }
    }
}

/// Four stripes along the road.
private nonisolated struct Crossing: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in [-3.6, -1.2, 1.2, 3.6] {
                path.addRect(CGRect(x: rect.midX + x - 0.65, y: rect.midY - 2.9, width: 1.3, height: 5.8))
            }
        }
    }
}

/// You.
private nonisolated struct Arrow: Shape {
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
