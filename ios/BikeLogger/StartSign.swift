import RideCore
import SwiftUI

/// The sign that starts a ride: petrol, with a thin line inside its edge, like a street-name sign.
struct StartSign: View {
    /// As wide as the tab bar under it.
    static let width = 274.0, height = 68.0, radius = 14.0
    /// Next to its own size on Home's map.
    static let arrowSize = 1.35

    /// The middle of the arrow, from the left end of the sign.
    static func arrow(hasPlace: Bool) -> Double { hasPlace ? 40 : 72 }

    /// Where the ride goes. Nil for a ride without directions.
    var place: (name: String, miles: String)?
    /// Which way the arrow points, in degrees clockwise from the top of the screen.
    var turn = 0.0
    /// The arrow can be out on the map.
    var hasArrow = true

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Self.radius).fill(Color(.plate))
            RoundedRectangle(cornerRadius: 9.5).inset(by: 5.5).stroke(.white.opacity(0.5), lineWidth: 1.5)
            if hasArrow {
                RideArrow(size: Self.arrowSize)
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(turn))
                    .position(x: Self.arrow(hasPlace: place != nil), y: Self.height / 2)
            }
            if let place {
                VStack(alignment: .leading, spacing: 0) {
                    Text(place.name).font(.custom("FunnelDisplay-ExtraBold", fixedSize: 22)).minimumScaleFactor(0.7)
                    Text("Start ride, \(place.miles) miles").font(.custom("FunnelSans-Bold", fixedSize: 16))
                }
                .lineLimit(1)
                .padding(.leading, 72)
                .padding(.trailing, 16)
                .transition(.opacity)
            } else {
                Text("Start ride")
                    .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 25))
                    .padding(.leading, 102)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .frame(width: Self.width, height: Self.height)
        .contentShape(.rect)
    }
}

/// The app's arrow, pointing up, in its size on Home's map.
struct RideArrow: View {
    static let length = 22.5
    let size: Double

    var body: some View {
        RiderArrow().frame(width: Self.length * size, height: Self.length * size).rotationEffect(.degrees(-90))
    }
}

/// The name of a place on Home's map: on a post there, or at the edge of the map with an arrow.
struct PlaceSign: View {
    private static let font = "FunnelSans-Bold", fontSize = 17.0, widest = 170.0

    let name: String
    let spot: PlateSpot

    var body: some View {
        HStack(spacing: 7) {
            if let arrow = spot.arrow {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .heavy)).frame(width: 18)
                    .rotationEffect(.degrees(arrow))
            }
            Text(name).font(.custom(Self.font, fixedSize: Self.fontSize)).lineLimit(1).frame(maxWidth: Self.widest)
        }
        .fixedSize()
        .foregroundStyle(Color(.page))
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(Color(.ink), in: .rect(cornerRadius: 9))
        .background { RoundedRectangle(cornerRadius: 9).stroke(Color(.page), lineWidth: 6) }
        .background { if spot.arrow == nil { post } }
    }

    /// Down to the place, wherever the plate had to go.
    private var post: some View {
        ZStack {
            Rectangle().frame(width: 4, height: 40).offset(y: 20)
            Circle().stroke(Color(.page), lineWidth: 5).frame(width: 10, height: 10).offset(y: PlateSpot.post)
            Circle().frame(width: 10, height: 10).offset(y: PlateSpot.post)
        }
        .foregroundStyle(Color(.ink))
        .offset(x: spot.foot.x - spot.plate.x)
    }

    /// Before it's drawn, to know how close to the edge it can go.
    static func width(_ name: String) -> Double {
        guard let font = UIFont(name: font, size: fontSize) else { return widest }
        return min(widest, (name as NSString).size(withAttributes: [.font: font]).width) + 47
    }
}
