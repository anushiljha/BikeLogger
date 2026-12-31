import Persistence
import RideCore
import SwiftUI
import UIKit

/// The streets and your rides, drawn once as a picture, north up. Home only turns, moves and zooms it.
/// Drawing 10,000 corners again for every degree the phone turns would cost far more battery.
nonisolated struct MapPicture: Identifiable, Sendable {
    /// What a picture shows, and so whether an older one will do.
    struct Order: Equatable, Sendable {
        let look: MapLook
        let middle: MapPoint
        /// Points for each meter.
        let scale: Double
        /// Goes up when the rides, the map file or the colors change.
        let version: Int

        /// The middle can be a little off, since a picture reaches past the screen.
        func isGood(for other: Order) -> Bool {
            look == other.look && version == other.version && abs(scale / other.scale - 1) < 0.01
                && hypot(middle.x - other.middle.x, middle.y - other.middle.y) * other.scale < 60
        }
    }

    /// In points. It's round, fades out at its edge, and covers the screen whichever way it's turned.
    static let size = 1080.0
    /// Below this, streets are too close together to be seen, and there would be far too many.
    private static let smallestStreets = 0.029

    let id = UUID()
    let order: Order
    let image: UIImage

    /// Takes a tenth of a second or two, so it's never done on the main thread, which moves the map.
    @concurrent
    static func draw(_ order: Order, rides: [RideLines], colors: MapColors) async -> MapPicture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(colors.page.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.saveGState()
            // From here on it's drawn in the map's meters.
            context.translateBy(x: size / 2, y: size / 2)
            context.scaleBy(x: order.scale, y: -order.scale)
            context.translateBy(x: -order.middle.x, y: -order.middle.y)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if order.scale > smallestStreets { drawStreets(order, colors, in: context) }
            drawRides(rides, order, colors, in: context)
            context.restoreGState()
            fadeEdge(of: context)
        }
        return MapPicture(order: order, image: image)
    }

    private static func drawStreets(_ order: Order, _ colors: MapColors, in context: CGContext) {
        let scale = order.scale, near = nearness(scale)
        // Up close, streets are as wide as they look on the ride screen, and from far away just thin lines.
        let narrow = min(1, pow(scale / 0.1, 0.6))
        func width(_ far: Double, _ close: Double) -> Double { (far + (close - far) * near) * narrow }
        guard let map = try? StreetMap(url: MapFile.url),
              let squares = try? map.area(within: size / 2 / scale, of: order.middle, hasBuildings: near > 0.3)
        else { return }
        // In one path, so an island stays open.
        func add(_ outlines: [[MapPoint]]) {
            for outline in outlines {
                context.addLines(between: outline.map(CGPoint.init))
                context.closePath()
            }
        }
        func stroke(_ lines: [MapSquare.Line], width: Double) {
            context.stroke(lines.map(\.points), width: width, scale: scale, color: colors.road)
        }
        add(squares.flatMap(\.parks))
        context.setFillColor(colors.park.cgColor)
        context.fillPath()
        add(squares.flatMap(\.water))
        context.setFillColor(colors.water.cgColor)
        context.fillPath()
        if near > 0.3 {
            add(squares.flatMap(\.buildings))
            context.setFillColor(colors.roof.cgColor)
            context.setStrokeColor(colors.roofEdge.cgColor)
            context.setLineWidth(0.75 / scale)
            context.drawPath(using: .fillStroke)
        }
        let lines = squares.flatMap(\.lines)
        if scale > 0.06 { stroke(lines.filter { !$0.isStreet }, width: width(1.4, 3)) }
        stroke(lines.filter(\.isStreet), width: width(3.4, 8))
    }

    private static func drawRides(_ rides: [RideLines], _ order: Order, _ colors: MapColors, in context: CGContext) {
        guard order.look != .streets else { return }
        let scale = order.scale, paint = colors.paint.withAlphaComponent(order.look == .roads ? 1 : 0.25)
        // Paint on the road, with the square ends that has.
        context.setLineCap(.butt)
        context.stroke(rides.filter { $0.weeksAgo == 0 }.flatMap(\.newRoads), width: 14, scale: scale, color: paint)
        context.setLineCap(.round)
        // One at a time, so a road gets darker the more often you've ridden it. The newest is on top.
        for (index, ride) in rides.enumerated().reversed() {
            let ink = switch order.look {
            case .roads: index == 0 ? 1 : 0.24
            case .week(let weeksAgo): ride.weeksAgo == weeksAgo ? 1 : 0.1
            case .quiet, .streets: 0.24
            }
            context.stroke(
                ride.ridden, width: ink == 1 ? 5.5 : 5, scale: scale, color: colors.ink.withAlphaComponent(ink)
            )
        }
    }

    private static func fadeEdge(of context: CGContext) {
        let colors = [UIColor.black.cgColor, UIColor.clear.cgColor] as CFArray
        guard let fade = CGGradient(colorsSpace: nil, colors: colors, locations: [0.88, 1]) else { return }
        let middle = CGPoint(x: size / 2, y: size / 2)
        context.setBlendMode(.destinationIn)
        context.drawRadialGradient(
            fade, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: size / 2,
            options: .drawsAfterEndLocation
        )
    }
}

/// How the rides are drawn.
nonisolated enum MapLook: Equatable, Sendable {
    /// The last one in full, and the others darker the more often a road was ridden.
    case roads
    /// All of them behind the way to a place.
    case quiet
    /// One week in full.
    case week(Int)
    /// None.
    case streets
}

/// A ride as the map draws it.
nonisolated struct RideLines: Sendable {
    let ridden, newRoads: [[MapPoint]]
    let weeksAgo: Int

    /// Newest first. A recording made to try something out isn't a ride to look back at.
    @concurrent
    static func all(_ rides: [PastRide], newRoads: [PastRide.ID: NewRoads], on grid: MapGrid) async -> [RideLines] {
        rides.filter(\.track.isRealRide).map { ride in
            RideLines(
                ridden: ride.track.split(at: ride.coverage.gaps).ridden.map { $0.map(grid.point) },
                newRoads: (newRoads[ride.id]?.stretches ?? []).map { $0.map(grid.point) },
                weeksAgo: ride.weeksAgo
            )
        }
    }
}

/// The app's colors as they are by day or at night, since a picture is only one of the two.
nonisolated struct MapColors: Sendable {
    let page, park, water, roof, roofEdge, road, ink, paint: UIColor

    @MainActor init(isDark: Bool) {
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        func color(_ resource: ColorResource) -> UIColor { UIColor(resource: resource).resolvedColor(with: traits) }
        page = color(.page)
        park = color(.park)
        water = color(.water)
        roof = color(.roof)
        roofEdge = color(.roofEdge)
        road = color(.road)
        ink = color(.ink)
        paint = color(.paint)
    }
}

/// 1 when the map is close enough for buildings and names, and 0 from far away.
nonisolated func nearness(_ scale: Double) -> Double { min(max((scale - 0.17) / 0.135, 0), 1) }

nonisolated extension CGPoint {
    init(_ point: MapPoint) { self.init(x: point.x, y: point.y) }
    init(_ point: HomeCamera.Point) { self.init(x: point.x, y: point.y) }
}

private nonisolated extension CGContext {
    /// `width` is in points, but the lines are in meters. Corners too close together to be seen are left out.
    func stroke(_ lines: [[MapPoint]], width: Double, scale: Double, color: UIColor) {
        for line in lines { addLines(between: thinned(line, apart: 1.5 / scale).map(CGPoint.init)) }
        setStrokeColor(color.cgColor)
        setLineWidth(width / scale)
        strokePath()
    }
}
