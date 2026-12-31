import Persistence
import RideCore
import SwiftUI

/// Plays when iOS starts the app. The arrow from the map rides your last ride, its line rolls
/// up into the back wheel of the bike on the icon, and the screen folds into the Start ride
/// sign. With no ride to draw, the arrow just turns into the rider.
struct SplashScreen: View {
    enum Stage {
        case playing
        /// Home can be seen and tapped again.
        case folding
        case over
    }

    let store: RideStore
    /// Where the Start ride sign is on the screen.
    let sign: CGRect
    @Binding var stage: Stage
    /// Nil until the last ride has been read. Until then it's plain petrol, like the picture
    /// iOS shows while the app starts.
    @State private var film: SplashFilm?
    @State private var start = Date.distantFuture
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: film == nil)) { timeline in
            Canvas { context, size in
                if let film {
                    film.draw(at: timeline.date.timeIntervalSince(start), sign: sign, size: size, in: context)
                } else {
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(.petrol)))
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(.rect)
        .onTapGesture { fadeOut(over: 0.2) }
        .allowsHitTesting(stage == .playing)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        guard !reduceMotion else { return fadeOut(over: 0.4) }
        // A quarter mile, so a recording made to try something out doesn't count.
        let route = try? await store.lastRoute(atLeast: 402)
        let film = SplashFilm(route: route ?? [])
        // A moment for iOS to finish opening the app.
        start = .now + 0.25
        self.film = film
        do {
            try await Task.sleep(for: .seconds(0.25 + film.fold.lowerBound))
            withAnimation { stage = .folding }
            try await Task.sleep(for: .seconds(film.fold.upperBound - film.fold.lowerBound))
            stage = .over
        } catch {
            // It was skipped.
        }
    }

    private func fadeOut(over seconds: Double) {
        withAnimation(.easeOut(duration: seconds)) { stage = .over }
    }
}

/// Every frame of the splash screen. Times are in seconds. Places are in points from the
/// middle of the screen, or on the icon, whose drawing is turned and made smaller.
struct SplashFilm {
    private static let white = Color(red: 0.957, green: 0.965, blue: 0.98)
    /// The record button of the icon. Nowhere else in the app is red.
    private static let red = Color(red: 1, green: 0.231, blue: 0.275)

    // On the icon.
    private static let hub = CGPoint(x: 284, y: 640), frontHub = CGPoint(x: 740, y: 640)
    private static let head = CGPoint(x: 704, y: 238), road = 804.0, lineWidth = 32.0

    // On the screen.
    private static let scale = 0.3404, tilt = -12 * Double.pi / 180
    private static let bike = looking(at: CGPoint(x: 534, y: 520), from: CGPoint(x: 0, y: -20), scale: scale)
    private static let rider = RiderArrow.middle.applying(bike)

    private let line: RollingLine?
    /// When the screen folds into the sign.
    let fold: ClosedRange<Double>
    private let backWheel, frontWheel, headDrop, button: ClosedRange<Double>

    /// With no route, the arrow turns into the rider where it is.
    init(route: [Place]) {
        let wheel = [CGPoint(x: -120, y: Self.road)] + Self.wheel(around: Self.hub)
        line = RollingLine(
            ride: route, width: 250, height: 340, middle: .init(x: 0, y: -10),
            wheel: wheel.map { $0.applying(Self.bike) }.map { .init(x: $0.x, y: $0.y) }
        )
        if line != nil {
            (backWheel, frontWheel, headDrop) = (1.4...2.12, 1.82...2.3, 2.08...2.4)
            (button, fold) = (2.26...2.52, 2.72...3.4)
        } else {
            (backWheel, frontWheel, headDrop) = (0.82...1.42, 0.94...1.54, 1.33...1.66)
            (button, fold) = (1.56...1.82, 2.1...2.8)
        }
    }

    func draw(at time: Double, sign: CGRect, size: CGSize, in context: GraphicsContext) {
        let folded = easeInOut(part(of: fold, at: time))
        var screen = context
        // At the end the real sign, with its words, shows through.
        screen.opacity = 1 - part(of: fold.upperBound - 0.11...fold.upperBound, at: time)

        let ink = part(of: 0.45...0.95, at: folded)
        let ground = ground(folded: folded, sign: sign, size: size)
        // The end of the sign that the arrow lands on stays petrol. The two parts don't overlap,
        // or one would show through the other at the end.
        let tip = between(0, sign.maxX - DirectionSign.tip, folded).rounded()
        for (left, right, color) in [(0, tip, Color.primary), (tip, size.width, Color(.plate))] {
            var part = screen
            part.clip(to: Path(CGRect(x: left, y: 0, width: right - left, height: size.height)))
            part.fill(ground, with: .color(Color(.petrol).mix(with: color, by: ink)))
        }

        var middle = screen
        middle.translateBy(x: size.width / 2, y: size.height / 2)
        drawBike(at: time, in: middle)

        // Its tip goes to where the sign's own arrow has it.
        let small = 22 / RiderArrow.length
        let landing = CGPoint(
            x: sign.maxX - DirectionSign.arrowMargin - RiderArrow.nose * small - size.width / 2,
            y: sign.midY - size.height / 2
        )
        var arrow = arrow(at: time)
        arrow.spot = between(arrow.spot, landing, folded)
        arrow.turn = between(arrow.turn, RiderArrow.slope, folded)
        arrow.scale = between(arrow.scale, small, folded)
        let path = RiderArrow.icon.applying(
            CGAffineTransform(translationX: arrow.spot.x, y: arrow.spot.y).rotated(by: arrow.turn).scaledBy(x: arrow.scale, y: arrow.scale)
        )
        middle.fill(path, with: .color(Self.white))
        middle.stroke(path, with: .color(Self.white), style: StrokeStyle(lineWidth: 6 * arrow.scale, lineJoin: .round))
    }

    /// The whole screen at first, and the sign at the end.
    private func ground(folded: Double, sign: CGRect, size: CGSize) -> Path {
        // The tip starts on the right edge, level with where it ends. That way the sign is
        // covered all the time.
        let screen = [
            CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: sign.midY),
            CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height),
        ]
        guard folded > 0 else { return Path(CGRect(origin: .zero, size: size)) }
        let corners = zip(screen, DirectionSign.corners(in: sign)).map { between($0, $1, folded) }
        // As round as the phone's own corners at first, except for the tip.
        let radius = between(54, DirectionSign.radius, folded)
        return Path(corners: corners, radii: [radius, radius, DirectionSign.radius, radius, radius])
    }

    // MARK: The bike

    private func drawBike(at time: Double, in context: GraphicsContext) {
        // Before the screen folds, everything but the arrow shrinks in under it.
        let gone = easeInOut(part(of: fold.lowerBound - 0.06...fold.lowerBound + 0.24, at: time))
        guard gone < 1 else { return }
        let scale = Self.scale * (1 - gone)
        let bike = Self.looking(at: RiderArrow.middle, from: Self.rider, scale: scale)
        let stroke = StrokeStyle(lineWidth: Self.lineWidth * scale, lineJoin: .round)
        func draw(_ points: [CGPoint], until part: Double = 1) {
            let path = Path { $0.addLines(points) }.trimmedPath(from: 0, to: part)
            context.stroke(path.applying(bike), with: .color(Self.white), style: stroke)
        }
        func disk(_ middle: CGPoint, radius: Double, color: Color) {
            let circle = Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
            context.fill(circle.applying(bike), with: .color(color))
        }

        let rolled = part(of: backWheel, at: time)
        if let line, rolled < 1 {
            let points = rolled > 0 ? line.points(rolledUp: rolled) : line.ride(until: ridden(at: time))
            let path = Path { $0.addLines(points.map { CGPoint(x: $0.x, y: $0.y) }) }
            context.stroke(path, with: .color(Self.white), style: stroke)
        } else {
            // Without a ride, the road runs out of the wheel while the wheel is drawn.
            let drawn = smooth(rolled)
            draw([CGPoint(x: Self.hub.x, y: Self.road), CGPoint(x: Self.hub.x - 900, y: Self.road)], until: drawn)
            draw(Self.wheel(around: Self.hub), until: drawn)
        }
        draw(Self.wheel(around: Self.frontHub), until: smooth(part(of: frontWheel, at: time)))

        let dropped = part(of: headDrop, at: time)
        if dropped > 0 {
            let height = 420 * (1 - overshoot(dropped))
            disk(CGPoint(x: Self.head.x, y: Self.head.y - height), radius: 66, color: Self.white)
        }
        disk(Self.hub, radius: 72 * overshoot(part(of: button, at: time)), color: Self.red)
    }

    /// From the bottom, the way a road would roll up into it.
    private static func wheel(around hub: CGPoint) -> [CGPoint] {
        (0...120).map { step in
            let angle = (0.5 - 2 * Double(step) / 120) * .pi
            return CGPoint(x: hub.x + 164 * cos(angle), y: hub.y + 164 * sin(angle))
        }
    }

    /// Puts a place on the icon at a place on the screen.
    private static func looking(at place: CGPoint, from spot: CGPoint, scale: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: spot.x, y: spot.y)
            .rotated(by: tilt).scaledBy(x: scale, y: scale).translatedBy(x: -place.x, y: -place.y)
    }

    // MARK: The arrow

    /// How much of the last ride the arrow has done.
    private func ridden(at time: Double) -> Double { smooth(part(of: 0.22...1.4, at: time)) }

    private func arrow(at time: Double) -> (spot: CGPoint, turn: Double, scale: Double) {
        let appeared = overshoot(part(of: 0...0.3, at: time))
        guard let line else {
            let turned = easeInOut(part(of: 0.42...0.95, at: time))
            return (
                between(.zero, Self.rider, turned), between(RiderArrow.slope - .pi / 2, Self.tilt, turned),
                Self.scale * between(0.8, 1, turned) * appeared
            )
        }
        let ridden = ridden(at: time), end = line.ride(until: ridden).last!
        let way = line.way(at: ridden) + RiderArrow.slope
        // It leaves the line and becomes the rider, turning the short way.
        let left = easeInOut(part(of: 1.42...2.08, at: time))
        return (
            between(CGPoint(x: end.x, y: end.y), Self.rider, left),
            way + (Self.tilt - way).remainder(dividingBy: 2 * .pi) * left,
            Self.scale * between(0.46, 1, left) * appeared
        )
    }
}

/// The rider on the icon, as the arrow in the Start ride sign: pointing right.
nonisolated struct RiderArrow: Shape {
    /// Where it turns around, on the icon.
    static let middle = CGPoint(x: 481, y: 463)
    /// The icon has it on a slope. This turn makes it point right.
    static let slope = 37.9 * Double.pi / 180
    /// How long it is, and how much of that is ahead of its middle.
    static let length = 333.0, nose = 222.0
    /// As the icon has it, around its middle.
    static let icon = Path { path in
        path.addLines([
            CGPoint(x: 175, y: -137), CGPoint(x: -194.7, y: -68.5), CGPoint(x: -2.8, y: 1.9), CGPoint(x: 19.1, y: 205.1),
        ])
        path.closeSubpath()
    }

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / Self.length
        return Self.icon.applying(
            CGAffineTransform(translationX: rect.maxX - Self.nose * scale, y: rect.midY)
                .rotated(by: Self.slope).scaledBy(x: scale, y: scale)
        )
    }
}

// MARK: Moving

/// How far along something is, from 0 to 1.
private nonisolated func part(of range: ClosedRange<Double>, at time: Double) -> Double {
    min(max((time - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
}

private nonisolated func between(_ a: Double, _ b: Double, _ part: Double) -> Double {
    a + (b - a) * part
}

private nonisolated func between(_ a: CGPoint, _ b: CGPoint, _ part: Double) -> CGPoint {
    CGPoint(x: between(a.x, b.x, part), y: between(a.y, b.y, part))
}

private nonisolated func smooth(_ part: Double) -> Double { part * part * (3 - 2 * part) }

/// Goes a little too far and comes back.
private nonisolated func overshoot(_ part: Double) -> Double {
    part <= 0 ? 0 : 1 + 2.4 * pow(part - 1, 3) + 1.4 * pow(part - 1, 2)
}
