import Persistence
import RideCore
import SwiftUI

/// The streets around you during a ride, turned so that you ride up, or the whole route so
/// far. The streets are drawn once for each GPS fix. Until the next one they only turn and
/// move, to spare the battery.
struct LiveMap: View {
    let recorder: RideRecorder
    /// Where Home had you, for until the first GPS fix and until you ride.
    let start: Place?, startHeading: Double?
    let isWholeRoute: Bool
    let isRecording, isPaused: Bool
    let colors: RideColors
    /// Nil until your PC has sent the map. Then only the way you came is drawn.
    @State private var streets: StreetMap?
    @State private var drawing: Drawing?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What a GPS fix changes.
    private struct Drawing {
        var camera: RideCamera
        let around: Surroundings
        /// Where the picture of the streets has its middle.
        let middle: MapPoint
        /// Every place before this fix. From the last one on, the line grows with the arrow.
        let route: [MapPoint]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let drawing { map(drawing) }
        }
        .frame(width: RideCamera.width, height: RideCamera.height, alignment: .topLeading)
        .overlay(alignment: .bottom) { floor }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(isWholeRoute ? "The whole route so far" : "The streets within 150 meters")
        .onAppear {
            streets = try? StreetMap(url: MapFile.url)
            follow()
        }
        .onChange(of: recorder.track.here) { follow() }
        .onChange(of: scenePhase) { follow() }
        .onChange(of: isWholeRoute) {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) {
                drawing?.camera.zoom = isWholeRoute ? 1 : 0
            }
        }
    }

    private func follow() {
        // Nobody sees it while the phone is locked.
        guard scenePhase != .background, let place = recorder.track.here ?? start else { return }
        let grid = streets?.grid ?? MapGrid(around: recorder.track.route.first ?? place)
        let here = grid.point(place)
        let before = drawing?.camera
        // After a break, or a while on the Lock Screen, the map doesn't slide all the way.
        let isFar = before.map { hypot(here.x - $0.here.x, here.y - $0.here.y) > 50 } ?? true

        var route = recorder.track.route.map(grid.point)
        if route.count > 1, route.last == here { route.removeLast() }
        if let before, !isFar { route.append(before.here) }

        let heading = recorder.track.heading ?? startHeading ?? 0
        let squares = (try? streets?.squares(within: Surroundings.drawn, of: here)) ?? []
        withAnimation(isFar || reduceMotion ? nil : .linear(duration: 1)) {
            drawing = Drawing(
                camera: RideCamera(
                    here: here, heading: before?.heading(turnedTo: heading) ?? heading,
                    zoom: isWholeRoute ? 1 : 0, route: route
                ),
                around: Surroundings(around: here, heading: heading, squares: squares, route: route),
                middle: here, route: route
            )
        }
    }

    @ViewBuilder private func map(_ drawing: Drawing) -> some View {
        let camera = drawing.camera
        StreetPicture(around: drawing.around, middle: drawing.middle, colors: colors)
            .modifier(OnMap(camera: camera, spot: .place(drawing.middle), isFlat: true))
            .mask(alignment: .topLeading) { nearYou.modifier(OnMap(camera: camera, spot: .you, isFlat: true)) }
        // Zoomed out, the route gets thinner with the streets, but stays easy to see.
        let wholeWidth = max(4, 9 * camera.scale / RideCamera.pointsPerMeter)
        RouteLine(camera: camera, places: drawing.route.suffix(1), isWhole: false)
            .stroke(colors.ink, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
        RouteLine(camera: camera, places: drawing.route, isWhole: true)
            .stroke(colors.ink, style: StrokeStyle(lineWidth: wholeWidth, lineCap: .round, lineJoin: .round))
            .opacity(camera.zoom)
        if isRecording {
            ForEach(drawing.around.signs, id: \.point) { sign in
                Group {
                    if sign.kind == .stop { StopSign(scale: 1.4) } else { TrafficLight(scale: 1.4) }
                }
                .modifier(OnMap(camera: camera, spot: .beside(sign)))
            }
            .opacity(1 - camera.zoom)
        }
        you.modifier(OnMap(camera: camera, spot: .you))
    }

    /// The streets end by fading out, not at a hard edge.
    private var nearYou: some View {
        let radius = Surroundings.reach * RideCamera.pointsPerMeter
        return RadialGradient(
            stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
            center: .center, startRadius: 0, endRadius: radius
        )
        .frame(width: 2 * radius, height: 2 * radius)
    }

    /// A dot while the ride is paused or nothing is recorded.
    @ViewBuilder private var you: some View {
        if isRecording && !isPaused {
            Arrow()
                .fill(colors.ink)
                .background { Arrow().stroke(colors.page, style: StrokeStyle(lineWidth: 8, lineJoin: .round)) }
                .frame(width: 32.2, height: 38)
                // The point it turns around is a little below the middle of its shape.
                .offset(y: -2.9)
        } else {
            Circle()
                .fill(colors.ink)
                .background { Circle().stroke(colors.page, lineWidth: 5) }
                .frame(width: 22, height: 22)
        }
    }

    /// The map fades out above the numbers.
    private var floor: some View {
        LinearGradient(
            stops: [.init(color: colors.page.opacity(0), location: 0), .init(color: colors.page, location: 0.7)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 87)
    }
}

/// Parks, water, buildings, streets, crossings and the way you came, north up around `middle`.
private struct StreetPicture: View {
    let around: Surroundings
    let middle: MapPoint
    let colors: RideColors

    var body: some View {
        let size = 2 * Surroundings.drawn * RideCamera.pointsPerMeter
        Canvas { context, _ in
            func spot(_ place: MapPoint) -> CGPoint {
                CGPoint(
                    x: size / 2 + (place.x - middle.x) * RideCamera.pointsPerMeter,
                    y: size / 2 - (place.y - middle.y) * RideCamera.pointsPerMeter
                )
            }
            func draw(_ lines: [[MapPoint]], width: Double, color: Color) {
                var path = Path()
                for line in lines { path.addLines(line.map(spot)) }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            // In one path, so an island stays open, and a building that is in the map twice isn't
            // drawn twice.
            func shape(_ outlines: [[MapPoint]]) -> Path {
                Path { path in
                    for outline in outlines {
                        path.addLines(outline.map(spot))
                        path.closeSubpath()
                    }
                }
            }
            context.fill(shape(around.parks), with: .color(colors.park))
            context.fill(shape(around.water), with: .color(colors.water))
            // Under the roads, because those are drawn wider than they are.
            let buildings = shape(around.buildings)
            context.fill(buildings, with: .color(colors.roof))
            context.stroke(buildings, with: .color(colors.roofEdge), lineWidth: 0.75)
            draw(around.paths, width: 8, color: colors.road)
            draw(around.streets, width: 14, color: colors.road)
            for crossing in around.crossings {
                let place = spot(crossing.point)
                let turned = CGAffineTransform(translationX: place.x, y: place.y)
                    .rotated(by: (crossing.heading ?? 0) * .pi / 180)
                context.fill(Crossing(scale: 1.4).path(in: .zero).applying(turned), with: .color(colors.crossing))
            }
            draw(around.route, width: 9, color: colors.ink)
        }
        .frame(width: size, height: size)
    }
}

/// Puts a view's middle at a place on the map. Everything on the map moves by the same
/// camera, worked out again for each frame, so nothing slides off its street.
private nonisolated struct OnMap: GeometryEffect {
    nonisolated enum Spot {
        case you
        case place(MapPoint)
        case beside(MapSquare.Sign)
    }

    var camera: RideCamera
    let spot: Spot
    /// Whether it turns and shrinks with the map. Signs stay upright.
    var isFlat = false

    var animatableData: RideCamera.Movement {
        get { camera.movement }
        set { camera.movement = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let point = switch spot {
        case .you: camera.point(camera.here)
        case .place(let place): camera.point(place)
        case .beside(let sign): camera.point(beside: sign)
        }
        var transform = CGAffineTransform(translationX: point.x, y: point.y)
        if isFlat {
            let scale = camera.scale / RideCamera.pointsPerMeter
            transform = transform.rotated(by: -camera.heading * .pi / 180).scaledBy(x: scale, y: scale)
        }
        return ProjectionTransform(transform.translatedBy(x: -size.width / 2, y: -size.height / 2))
    }
}

/// The way you came, up to the arrow.
private nonisolated struct RouteLine: Shape {
    var camera: RideCamera
    let places: [MapPoint]
    let isWhole: Bool

    init(camera: RideCamera, places: some Sequence<MapPoint>, isWhole: Bool) {
        self.camera = camera
        self.places = Array(places)
        self.isWhole = isWhole
    }

    var animatableData: RideCamera.Movement {
        get { camera.movement }
        set { camera.movement = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Thousands of places, for something that can't be seen yet.
        if isWhole && camera.zoom == 0 { return Path() }
        return Path { path in
            path.addLines((places + [camera.here]).map { place in
                let point = camera.point(place)
                return CGPoint(x: point.x, y: point.y)
            })
        }
    }
}

private nonisolated extension RideCamera {
    typealias Movement = AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>

    /// What SwiftUI changes a little for each frame.
    var movement: Movement {
        get { AnimatablePair(AnimatablePair(here.x, here.y), AnimatablePair(heading, zoom)) }
        set {
            here = MapPoint(x: newValue.first.first, y: newValue.first.second)
            heading = newValue.second.first
            zoom = newValue.second.second
        }
    }
}
