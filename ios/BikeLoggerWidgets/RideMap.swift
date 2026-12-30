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
