import Persistence
import RideCore
import SwiftUI

/// Every road you've ridden, darker the more often, with your last ride on top. This week's new
/// ones are painted.
struct RoadsMap: View {
    /// Newest first.
    let rides: [PastRide]
    let newRoads: [PastRide.ID: NewRoads]

    var body: some View {
        // A recording made to try something out isn't a ride to look back at.
        let rides = rides.filter(\.track.isRealRide)
        Canvas { context, size in
            guard let last = rides.first, let start = last.track.route.first else { return }
            let grid = MapGrid(around: start)
            let places = rides.flatMap { $0.track.route.map(grid.point) }
            guard let fit = MapFit(places, width: size.width, height: size.height, margin: 26) else { return }
            for ride in rides where ride.isThisWeek {
                context.paint(newRoads[ride.id], on: grid, fit, width: 15)
            }
            for ride in rides.dropFirst() {
                context.stroke(ride.track.split(at: ride.coverage.gaps).ridden, on: grid, fit, Color(.ink).opacity(0.24), width: 5)
            }
            context.stroke(last.track.split(at: last.coverage.gaps).ridden, on: grid, fit, Color(.ink), width: 5.5)
            if let end = last.track.route.last { context.dot(at: fit.point(grid.point(end))) }
        }
        .accessibilityElement()
        .accessibilityLabel(
            rides.isEmpty ? "No roads ridden yet" : "Every road you have ridden. The more often, the darker, with your last ride on top. This week's new roads are painted."
        )
    }
}

/// A whole ride on the streets around it, north up. What wasn't recorded is dotted.
struct RoutePicture: View {
    let ride: PastRide
    let newRoads: NewRoads?
    /// Nil until it has been read, or if your PC hasn't sent the map.
    @State private var around: Around?

    private nonisolated struct Around: Sendable {
        let grid: MapGrid
        let streets, paths: [[MapPoint]]
    }

    var body: some View {
        let track = ride.track, (ridden, missing) = track.split(at: ride.coverage.gaps)
        Canvas { context, size in
            guard let start = track.route.first, let end = track.route.last else { return }
            let grid = around?.grid ?? MapGrid(around: start)
            guard let fit = MapFit(track.route.map(grid.point), width: size.width, height: size.height, margin: 36) else { return }
            if let around { drawStreets(around, near: track.route, fit, size: size, in: context) }
            // An edge in the color of the page keeps the streets off the paint.
            context.paint(newRoads, on: grid, fit, Color(.page), width: 23)
            context.paint(newRoads, on: grid, fit, width: 17)
            context.stroke(ridden, on: grid, fit, Color(.ink), width: 6)
            for stretch in missing {
                context.dots(for: stretch, on: grid, fit, width: 6)
            }
            for stretch in missing {
                context.label(for: stretch, on: grid, fit, in: size)
            }
            context.ring(at: fit.point(grid.point(start)))
            context.dot(at: fit.point(grid.point(end)))
        }
        .accessibilityElement()
        .accessibilityLabel(track.route.isEmpty ? "No route" : "Your whole ride on the streets around it")
        .task { around = await Self.around(track.route) }
    }

    /// Only the streets near the ride, fading out from it and toward the words and the numbers.
    private func drawStreets(_ around: Around, near route: [Place], _ fit: MapFit, size: CGSize, in context: GraphicsContext) {
        let width = 2 * Surroundings.reach * fit.scale
        context.drawLayer { layer in
            layer.clipToLayer { near in
                near.addFilter(.blur(radius: width * 0.09))
                near.stroke([route], on: around.grid, fit, .black, width: width)
            }
            layer.clipToLayer { middle in
                let fade = Gradient(stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                    .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
                ])
                middle.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(fade, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
                )
            }
            layer.stroke(around.paths, fit, Color(.road), width: 2)
            layer.stroke(around.streets, fit, Color(.road), width: 3.5)
        }
    }

    @concurrent
    private nonisolated static func around(_ route: [Place]) async -> Around? {
        guard let map = try? StreetMap(url: MapFile.url),
              let squares = try? map.squares(within: Surroundings.reach, of: route.map(map.grid.point))
        else { return nil }
        let lines = squares.flatMap(\.lines)
        return Around(
            grid: map.grid, streets: lines.filter(\.isStreet).map(\.points), paths: lines.filter { !$0.isStreet }.map(\.points)
        )
    }
}

/// The shape of a ride, for the list.
struct RouteThumbnail: View {
    let ride: PastRide
    let newRoads: NewRoads?

    var body: some View {
        let track = ride.track, (ridden, missing) = track.split(at: ride.coverage.gaps)
        Canvas { context, size in
            guard track.isRealRide, let start = track.route.first else { return }
            let grid = MapGrid(around: start)
            guard let fit = MapFit(track.route.map(grid.point), width: size.width, height: size.height, margin: 6) else { return }
            context.paint(newRoads, on: grid, fit, width: 11)
            context.stroke(ridden, on: grid, fit, Color(.ink), width: 4)
            for stretch in missing {
                context.dots(for: stretch, on: grid, fit, width: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the paint on the maps means, with a piece of it.
struct NewRoadsLine: View {
    let meters: Double

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Color(.paint)
                Color(.ink).frame(height: 5)
            }
            .frame(width: 30, height: 14)
            Text("\(milesText(meters)) miles on new roads").font(.reading).foregroundStyle(Color(.inkSoft))
        }
        .accessibilityElement(children: .combine)
    }
}

/// The ride so far, on the Whole route sign.
nonisolated struct SmallRoute: Shape {
    let route: [Place]

    func path(in rect: CGRect) -> Path {
        guard let first = route.first else { return Path() }
        let places = route.map(MapGrid(around: first).point)
        guard let fit = MapFit(places, width: rect.width, height: rect.height) else { return Path() }
        return Path { $0.addLines(fit.line(places).map(CGPoint.init)) }.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

private nonisolated extension CGPoint {
    init(_ point: MapFit.Point) {
        self.init(x: point.x, y: point.y)
    }
}

private extension GraphicsContext {
    /// Paint on the road, with the square ends that has.
    func paint(_ roads: NewRoads?, on grid: MapGrid, _ fit: MapFit, _ color: Color = Color(.paint), width: Double) {
        var path = Path()
        for stretch in roads?.stretches ?? [] {
            path.addLines(fit.line(stretch.map(grid.point), apart: 4).map(CGPoint.init))
        }
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
    }

    func stroke(_ lines: [[MapPoint]], _ fit: MapFit, _ color: Color, width: Double, dash: [CGFloat] = []) {
        var path = Path()
        for line in lines { path.addLines(fit.line(line).map(CGPoint.init)) }
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    func stroke(_ pieces: [[Place]], on grid: MapGrid, _ fit: MapFit, _ color: Color, width: Double) {
        stroke(pieces.map { $0.map(grid.point) }, fit, color, width: width)
    }

    /// Where nothing was recorded, in a straight line.
    func dots(for stretch: RideTrack.Missing, on grid: MapGrid, _ fit: MapFit, width: Double) {
        stroke([[grid.point(stretch.from), grid.point(stretch.to)]], fit, Color(.warn), width: width, dash: [0.1, width * 1.8])
    }

    /// How long nothing was recorded, above the dots or beside them.
    func label(for stretch: RideTrack.Missing, on grid: MapGrid, _ fit: MapFit, in box: CGSize) {
        let from = CGPoint(fit.point(grid.point(stretch.from))), to = CGPoint(fit.point(grid.point(stretch.to)))
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
        // At a right angle to the dots, on the side that's higher on the screen.
        var side = CGVector(dx: (to.y - from.y) / length, dy: (from.x - to.x) / length)
        if side.dy > 0 { side = CGVector(dx: -side.dx, dy: -side.dy) }
        func text(_ color: Color) -> ResolvedText {
            resolve(Text(lengthText(stretch.length, width: .abbreviated)).font(.strong).foregroundStyle(color))
        }
        let size = text(Color(.warn)).measure(in: CGSize(width: 200, height: 100))
        let away = 10 + abs(side.dx) * size.width / 2 + abs(side.dy) * size.height / 2
        func beside(_ away: Double) -> CGPoint {
            CGPoint(x: (from.x + to.x) / 2 + side.dx * away, y: (from.y + to.y) / 2 + side.dy * away)
        }
        // On the other side if it would be cut off at the edge of the screen.
        let isInside = CGRect(origin: .zero, size: box).insetBy(dx: size.width / 2 + 4, dy: size.height / 2).contains(beside(away))
        let spot = beside(isInside ? away : -away)
        // An edge in the color of the page keeps it readable on the streets.
        let edge = text(Color(.page))
        for step in 0..<12 {
            let angle = Double(step) * .pi / 6
            draw(edge, at: CGPoint(x: spot.x + 3 * cos(angle), y: spot.y + 3 * sin(angle)))
        }
        draw(text(Color(.warn)), at: spot)
    }

    /// Where the ride began.
    func ring(at point: MapFit.Point) {
        disk(at: point, radius: 9.5, Color(.ink))
        disk(at: point, radius: 4.5, Color(.page))
    }

    /// Where it ended.
    func dot(at point: MapFit.Point) {
        disk(at: point, radius: 11.5, Color(.page))
        disk(at: point, radius: 9, Color(.ink))
    }

    private func disk(at point: MapFit.Point, radius: Double, _ color: Color) {
        fill(
            Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)),
            with: .color(color)
        )
    }
}
