import Observation
import Persistence
import RideCore
import SwiftUI

/// A map that glides, turns and can be dragged, and the pictures it's made of. It has its own clock
/// instead of SwiftUI's animations, because a finger can catch it on its way.
@Observable
final class MovingMap {
    /// Nil until it's known where to look.
    private(set) var move: CameraMove?
    /// Between moves nothing is drawn, to spare the battery.
    private(set) var isMoving = false
    /// The one to show, and older ones that cover the screen until it's drawn.
    private(set) var pictures: [MapPicture] = []
    /// Nil until your PC has sent the map. Then only your rides are drawn.
    private(set) var streets: StreetMap?
    private(set) var grid: MapGrid?
    private(set) var look = MapLook.roads

    /// What is likely to be shown next, so that its picture is ready.
    @ObservationIgnored var standbys: [(look: MapLook, middle: MapPoint, scale: Double)] = []
    private var rides: [RideLines] = []
    private var colors = MapColors(isDark: false)
    private var version = 0
    /// Pictures from before this one are of a map that is gone.
    private var firstVersion = 0
    private var fileDate: Date?
    private var movesUntil = 0.0
    private var resting: Task<Void, Never>?
    private var drawing: Task<Void, Never>?

    /// In seconds, on the clock that `TimelineView` goes by.
    static var now: Double { Date.now.timeIntervalSinceReferenceDate }

    /// For one frame. At rest everything is where it was going.
    func time(_ date: Date) -> Double { isMoving ? date.timeIntervalSinceReferenceDate : .infinity }

    var camera: HomeCamera? { move?.camera(at: Self.now) }

    // MARK: Moving

    func glide(to camera: HomeCamera, over seconds: Double = 0.62) {
        guard let from = self.camera else { return jump(to: camera) }
        var to = camera
        to.heading = turned(from: from.heading, to: to.heading)
        move = CameraMove(from: from, to: to, start: Self.now, length: seconds)
        run(for: seconds)
        draw()
    }

    func jump(to camera: HomeCamera) {
        move = CameraMove(camera)
        draw()
    }

    func turn(to heading: Double) {
        move?.turn(to: heading, at: Self.now)
        run(for: 0.2)
    }

    /// Where it goes on to when a finger leaves it at this speed, in points a second.
    func coast(x: Double, y: Double) {
        guard let camera else { return }
        // How far that is, so that it leaves the finger without a jerk.
        glide(to: camera.dragged(x: x * 0.18, y: y * 0.18), over: 0.6)
    }

    /// Keeps the clock going, also for what moves on top of the map.
    func run(for seconds: Double) {
        movesUntil = max(movesUntil, Self.now + seconds)
        isMoving = true
        guard resting == nil else { return }
        resting = Task {
            while Self.now < movesUntil { try? await Task.sleep(for: .seconds(movesUntil - Self.now + 0.02)) }
            isMoving = false
            resting = nil
            tidy()
        }
    }

    // MARK: Pictures

    func show(_ look: MapLook) {
        self.look = look
        draw()
    }

    func use(isDark: Bool) {
        colors = MapColors(isDark: isDark)
        version += 1
        draw()
    }

    func use(_ rides: [RideLines]) {
        self.rides = rides
        version += 1
        draw()
    }

    /// Reads the map file again if your PC has sent a new one. Without one, the places are around `here`.
    /// Says whether places on the map are somewhere else now.
    @discardableResult func readFile(around here: Place) -> Bool {
        let date = try? FileManager.default.attributesOfItem(atPath: MapFile.url.path)[.modificationDate] as? Date
        guard grid == nil || date != fileDate else { return false }
        fileDate = date
        streets = try? StreetMap(url: MapFile.url)
        let before = grid
        grid = streets?.grid ?? before ?? MapGrid(around: here)
        version += 1
        return grid != before
    }

    /// Starts over, for a new map file, or to free their memory for a ride.
    func forget() {
        version += 1
        firstVersion = version
        pictures = []
        move = nil
    }

    /// Once every picture that was asked for is drawn.
    func ready() async { await drawing?.value }

    /// The one to show, and then the ones that are likely next.
    private var orders: [MapPicture.Order] {
        guard let move else { return [] }
        return ([(look: look, middle: move.to.middle, scale: move.to.scale)] + standbys).map { look, middle, scale in
            MapPicture.Order(look: look, middle: middle, scale: scale, version: version)
        }
    }

    private var missing: MapPicture.Order? {
        orders.first { order in !pictures.contains { $0.order.isGood(for: order) } }
    }

    /// One at a time. While one is drawn the map can move on, so then it looks again at what is missing.
    private func draw() {
        guard drawing == nil, missing != nil else { return }
        drawing = Task {
            while let order = missing {
                let picture = await MapPicture.draw(order, rides: rides, colors: colors)
                guard order.version >= firstVersion else { continue }
                withAnimation(pictures.isEmpty ? nil : .easeOut(duration: 0.25)) { pictures.append(picture) }
                // A long drag asks for many, and each takes 40 MB. The one before is still under the new one.
                let old = Set(pictures.dropLast(2).filter { old in !orders.contains { old.order.isGood(for: $0) } }.map(\.id))
                pictures.removeAll { old.contains($0.id) }
            }
            drawing = nil
            // Until the last one has faded in.
            try? await Task.sleep(for: .seconds(0.3))
            tidy()
        }
    }

    /// Throws away what can't be seen anymore. While the map moves, the old ones are still under it.
    private func tidy() {
        guard !isMoving, missing == nil else { return }
        let kept = orders.compactMap { order in pictures.last { $0.order.isGood(for: order) }?.id }
        pictures.removeAll { !kept.contains($0.id) }
    }

    /// From the farthest to the nearest, each with how much of it can be seen. Zooming goes from one to the
    /// next. Of two that are as near, the one to show is on top.
    func layers(at scale: Double) -> [(picture: MapPicture, opacity: Double)] {
        let sorted = pictures.enumerated().sorted { a, b in
            let (near, far) = (a.element.order.scale, b.element.order.scale)
            if abs(near / far - 1) > 0.02 { return near < far }
            let (isLast, isFirst) = (a.element.order.look == look, b.element.order.look == look)
            return isLast == isFirst ? a.offset < b.offset : isFirst
        }.map(\.element)
        return sorted.map { picture in
            let own = picture.order.scale
            guard let below = sorted.last(where: { $0.order.scale < own * 0.98 })?.order.scale else { return (picture, 1) }
            return (picture, min(max(log(scale / below) / log(own / below), 0), 1))
        }
    }
}

/// The pictures where the camera has them.
struct MapPictures: View {
    let map: MovingMap
    let camera: HomeCamera

    var body: some View {
        ForEach(map.layers(at: camera.scale), id: \.picture.id) { picture, opacity in
            Image(uiImage: picture.image)
                .scaleEffect(camera.scale / picture.order.scale)
                .rotationEffect(.degrees(-camera.heading))
                .position(CGPoint(camera.point(picture.order.middle)))
                .opacity(opacity)
        }
    }
}
