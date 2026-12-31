import RideCore
import SwiftUI

/// The map on Home, turned the way you face, with your dot, your street's name and the places you keep.
struct HomeMap: View {
    let home: HomeModel
    @State private var dragStart: HomeCamera?
    @State private var isDragging = false
    /// Goes back by itself, also when a call takes the finger away.
    @GestureState private var isTouching = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(paused: !home.map.isMoving)) { timeline in
            let time = home.map.time(timeline.date)
            ZStack(alignment: .topLeading) {
                Color(.page)
                if let camera = home.map.move?.camera(at: time) {
                    MapPictures(map: home.map, camera: camera)
                    Canvas { context, _ in draw(at: time, camera, in: context) }
                    fades
                    signs(camera)
                }
            }
        }
        .clipped()
        .contentShape(.rect)
        .gesture(touch)
        .onChange(of: isTouching) {
            guard !isTouching else { return }
            dragStart = nil
            isDragging = false
        }
        .onChange(of: colorScheme, initial: true) { home.map.use(isDark: colorScheme == .dark) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The streets around you, and every road you have ridden")
    }

    /// Under the words, and under the sign and the tabs.
    private var fades: some View {
        VStack(spacing: 0) {
            LinearGradient(
                stops: [
                    .init(color: Color(.page), location: 0), .init(color: Color(.page).opacity(0.94), location: 0.68),
                    .init(color: Color(.page).opacity(0), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: 176)
            Spacer()
            LinearGradient(colors: [Color(.page).opacity(0), Color(.page)], startPoint: .top, endPoint: .bottom).frame(height: 190)
        }
        .allowsHitTesting(false)
    }

    // MARK: Touching

    /// Drag the map, or tap your dot.
    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { finger in
                if dragStart == nil {
                    dragStart = home.map.camera
                    // A finger stops a map that is still gliding on.
                    if !home.isOnYou, let dragStart { home.map.jump(to: dragStart) }
                }
                let isFar = hypot(finger.translation.width, finger.translation.height) > 8
                guard let dragStart, isDragging || isFar, !home.isSearching else { return }
                isDragging = true
                home.dragged(from: dragStart, by: finger.translation)
            }
            .onEnded { finger in
                if isDragging { home.letGo(at: finger.velocity) } else { tapped(at: finger.location) }
                dragStart = nil
                isDragging = false
            }
    }

    private func tapped(at finger: CGPoint) {
        guard !home.isSearching else { return withAnimation(.settle(0.46)) { home.search(false) } }
        guard let camera = home.map.camera, let you = you(camera) else { return }
        if hypot(finger.x - you.x, finger.y - you.y) < 34 { home.rideAgain() }
    }

    private func you(_ camera: HomeCamera) -> CGPoint? {
        guard let here = home.here, let grid = home.map.grid else { return nil }
        return CGPoint(camera.point(grid.point(here)))
    }

    // MARK: Places

    @ViewBuilder private func signs(_ camera: HomeCamera) -> some View {
        let snapped = home.pull == nil ? nil : home.tip(on: camera).place
        ForEach(shown, id: \.self) { target in
            if let spot = home.plate(for: target, on: camera) {
                Button { if home.pull == nil { home.choose(target) } } label: { PlaceSign(name: target.name, spot: spot) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ride to \(target.name)")
                    .scaleEffect(snapped?.target == target ? 1.12 : 1)
                    .opacity(snapped == nil || snapped?.target == target ? 1 : 0.3)
                    .position(CGPoint(spot.plate))
                    .transition(.opacity)
            }
        }
    }

    /// The place you chose, or Home. Every place while the arrow is out.
    private var shown: [HomeModel.Target] {
        if home.isSearching || home.isLeaving { return [] }
        if home.pull != nil { return home.offered.map(\.target) }
        if let target = home.target { return [target] }
        return home.offered.filter { $0.id == home.places.home?.id }.map(\.target)
    }

    // MARK: Drawing

    private func draw(at time: Double, _ camera: HomeCamera, in context: GraphicsContext) {
        if let replay = home.replay { draw(replay, at: time, camera, in: context) }
        guard let you = you(camera) else { return }
        if let target = home.target, home.pull == nil, let grid = home.map.grid {
            context.dots(from: you, to: CGPoint(camera.point(grid.point(target.place))))
        }
        drawStreetName(camera, in: context)
        if let start = home.ringStart, time - start < 0.7 {
            let part = max(0, (time - start) / 0.7), radius = 13 + 60 * settling(part)
            let ring = Path(ellipseIn: CGRect(x: you.x - radius, y: you.y - radius, width: 2 * radius, height: 2 * radius))
            context.stroke(ring, with: .color(Color(.ink).opacity(0.5 * (1 - part))), lineWidth: 4)
        }
        guard !home.isLeaving else { return }
        var dot = context
        dot.translateBy(x: you.x, y: you.y)
        dot.rotate(by: .degrees((home.heading ?? 0) - camera.heading))
        let shape = Self.dot(hasNose: home.heading != nil)
        dot.stroke(shape, with: .color(Color(.page)), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
        dot.fill(shape, with: .color(Color(.ink)))
    }

    /// Its nose is the way you face, so there's none without the compass.
    private static func dot(hasNose: Bool) -> Path {
        Path { path in
            if hasNose {
                path.move(to: CGPoint(x: -9, y: -20))
                path.addLine(to: CGPoint(x: 0, y: -32))
                path.addLine(to: CGPoint(x: 9, y: -20))
                path.addQuadCurve(to: CGPoint(x: -9, y: -20), control: CGPoint(x: 0, y: -25))
                path.closeSubpath()
            }
            path.addEllipse(in: CGRect(x: -13, y: -13, width: 26, height: 26))
        }
    }

    /// Along the street, letter by letter, and only while the map is close.
    private func drawStreetName(_ camera: HomeCamera, in context: GraphicsContext) {
        let opacity = nearness(camera.scale) * 3 - 2
        guard opacity > 0, !home.isLeaving, let street = home.street else { return }
        var context = context
        context.opacity = min(1, opacity)
        let letters = street.name.map(String.init), spots = street.line.letters(
            widths: letters.map { StreetFont.width($0) / camera.scale }, gap: 38 / camera.scale, isFlipped: home.isNameFlipped
        )
        // First all of the edges, so that none covers the letter before.
        for isEdge in [true, false] {
            for (letter, spot) in zip(letters, spots) {
                let point = CGPoint(camera.point(spot.point))
                var place = context
                place.translateBy(x: point.x, y: point.y)
                place.rotate(by: .degrees(spot.heading - 90 - camera.heading))
                let text = place.resolve(Text(letter).font(StreetFont.font).foregroundStyle(Color(isEdge ? .page : .ink)))
                if isEdge {
                    for step in 0..<8 {
                        let angle = Double(step) * .pi / 4
                        place.draw(text, at: CGPoint(x: 2.5 * cos(angle), y: -14 + 2.5 * sin(angle)))
                    }
                } else {
                    place.draw(text, at: CGPoint(x: 0, y: -14))
                }
            }
        }
    }

    private func draw(_ replay: HomeModel.Replay, at time: Double, _ camera: HomeCamera, in context: GraphicsContext) {
        // All of them ride as fast, so the longest one arrives last.
        let part = min(max((time - replay.start) / HomeModel.Replay.length, 0), 1)
        let far = part * (replay.rides.map(\.meters).max() ?? 0)
        let transform = CGAffineTransform(camera)
        for (index, ride) in replay.rides.enumerated().reversed() {
            let whole = Path { $0.addLines(ride.line.map(CGPoint.init)) }
            let path = whole.trimmedPath(from: 0, to: min(1, far / ride.meters)).applying(transform)
            context.stroke(
                path, with: .color(Color(.ink).opacity(index == 0 ? 1 : 0.24)),
                style: StrokeStyle(lineWidth: index == 0 ? 5.5 : 5, lineCap: .round, lineJoin: .round)
            )
        }
        for ride in replay.rides where far < ride.meters {
            let point = CGPoint(camera.point(ride.point(at: far)))
            context.drawArrow(at: point, turn: ride.heading(at: far) - camera.heading, size: 1.15, edge: 5)
        }
    }
}

/// The arrow while it's out of its sign, over everything else on Home.
struct LooseArrow: View {
    let home: HomeModel

    var body: some View {
        TimelineView(.animation(paused: !home.map.isMoving)) { timeline in
            let time = home.map.time(timeline.date)
            Canvas { context, _ in
                guard let camera = home.map.move?.camera(at: time), let arrow = home.arrow(at: time, on: camera) else { return }
                let point = CGPoint(arrow.point)
                if home.pull != nil, let here = home.here, let grid = home.map.grid {
                    context.dots(from: CGPoint(camera.point(grid.point(here))), to: point)
                }
                // On its sign it's white, like the one that belongs there.
                let isOnSign = home.signFrame.contains(point) && !home.isLeaving
                context.drawArrow(at: point, turn: arrow.turn, size: arrow.size, edge: isOnSign ? 0 : 6, color: isOnSign ? .white : Color(.ink))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private enum StreetFont {
    static let font = Font.custom("FunnelSans-Bold", fixedSize: 14)
    private static let uiFont = UIFont(name: "FunnelSans-Bold", size: 14)

    static func width(_ letter: String) -> Double {
        uiFont.map { (letter as NSString).size(withAttributes: [.font: $0]).width } ?? 8
    }
}

private extension CGAffineTransform {
    /// From the map's meters to the screen.
    init(_ camera: HomeCamera) {
        self = CGAffineTransform(translationX: camera.spot.x, y: camera.spot.y)
            .rotated(by: -camera.heading * .pi / 180)
            .scaledBy(x: camera.scale, y: -camera.scale)
            .translatedBy(x: -camera.middle.x, y: -camera.middle.y)
    }
}

private extension GraphicsContext {
    /// The straight line to a place.
    func dots(from start: CGPoint, to end: CGPoint) {
        var line = Path()
        line.move(to: start)
        line.addLine(to: end)
        stroke(line, with: .color(Color(.ink)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, dash: [0.1, 9]))
    }

    /// The app's arrow around its middle, with an edge in the color of the page. `turn` is clockwise from up.
    func drawArrow(at point: CGPoint, turn: Double, size: Double, edge: Double, color: Color = Color(.ink)) {
        let length = RideArrow.length * size
        let shape = RiderArrow().path(in: CGRect(x: -length / 2, y: -length / 2, width: length, height: length))
        var context = self
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: .degrees(turn - 90))
        if edge > 0 { context.stroke(shape, with: .color(Color(.page)), style: StrokeStyle(lineWidth: edge, lineJoin: .round)) }
        context.fill(shape, with: .color(color))
    }
}
