import Observation
import Persistence
import RideCore
import SwiftUI

/// What Home shows: where the map looks, the place you chose, and the arrow while it's out of its sign.
@Observable
final class HomeModel {
    /// What flicking the miles goes through.
    enum Stop: Int, CaseIterable {
        case around, allRoads, lastWeek, weekBefore
    }

    /// A place on the map to ride to.
    struct Target: Hashable {
        let name: String
        let place: Place
    }

    /// The arrow under your finger.
    struct Pull {
        let start: Double
        var finger: CGPoint
        /// What it points at.
        var target: Target?
    }

    /// The arrow on its way to your dot when a ride starts, or back into the sign.
    struct Flight {
        let path: ArrowFlight
        let isToYou: Bool
    }

    /// Your rides, riding out again.
    struct Replay {
        static let length = 3.4
        let start: Double
        let rides: [RideAgain]
    }

    static let near = 0.305, far = 0.1
    /// How far a pinch goes: from 8 miles across the screen to a few houses.
    private static let zooms = 0.03...1.5
    private static let you = HomeCamera.Point(x: 201, y: 400)
    /// How long everything takes that isn't said here.
    private static let glide = 0.62

    let map = MovingMap()
    let places = KeptPlaces()

    private(set) var here: Place?
    /// The way the top of the phone points.
    private(set) var heading: Double?
    private(set) var stop = Stop.around
    /// Off once you've dragged the map, until "Back to me".
    private(set) var isOnYou = true
    /// Your own zoom while the map stays on you, until "Back to me".
    private var zoom: Double?
    private(set) var isSearching = false
    private(set) var target: Target?
    private(set) var pull: Pull?
    private(set) var flight: Flight?
    private(set) var replay: Replay?
    private var replaying: Task<Void, Never>?
    /// When your dot was tapped.
    private(set) var ringStart: Double?
    /// A ride has started, and Home is on its way out.
    private(set) var isLeaving = false
    private(set) var rideShows = false
    /// Which way the sign's arrow points, in degrees clockwise from the top of the screen.
    private(set) var signTurn = 0.0
    private(set) var street: (name: String, line: NamedStreet)?
    /// Whether the street's name reads the other way, so that it isn't upside down.
    private(set) var isNameFlipped = false
    /// Where the Start ride sign is on the screen.
    var signFrame = CGRect.zero
    @ObservationIgnored var reduceMotion = false

    private let compass = Compass()
    private var past: [PastRide] = []
    private var newRoads: [PastRide.ID: NewRoads] = [:]
    /// The day the rides were read, since last week is another one after Saturday.
    private var day: Date?
    private var rides: [RideLines] = []
    private var reading: Task<Void, Never>?
    private var isShowing = false

    init() {
        compass.changed = { [weak self] in self?.moved() }
    }

    // MARK: Where you are

    /// The compass is only on while Home shows.
    func show(_ shows: Bool) {
        guard shows != isShowing else { return }
        isShowing = shows
        if shows { compass.start() } else { compass.stop() }
    }

    func use(_ past: [PastRide], newRoads: [PastRide.ID: NewRoads]) {
        let today = Calendar.current.startOfDay(for: .now)
        guard past != self.past || newRoads != self.newRoads || today != day else { return }
        (self.past, self.newRoads, day) = (past, newRoads, today)
        if !readMap() { readRides() }
    }

    /// Your PC can have sent a new map file. Says whether the map starts over with it.
    @discardableResult func readMap() -> Bool {
        guard let place = here ?? lastEnd else { return false }
        let isNew = map.readFile(around: place)
        if isNew {
            map.forget()
            readRides()
        }
        findStreet()
        return isNew
    }

    private func readRides() {
        guard let grid = map.grid else { return }
        reading?.cancel()
        reading = Task {
            let lines = await RideLines.all(past, newRoads: newRoads, on: grid)
            guard !Task.isCancelled else { return }
            rides = lines
            map.use(lines)
            if map.move == nil { look() }
        }
    }

    private var lastEnd: Place? { past.first { $0.track.isRealRide }?.track.route.last }

    private func moved() {
        let isNewPlace = compass.place != here
        here = compass.place
        heading = compass.heading ?? heading
        if isNewPlace { readMap() }
        if isOnYou, stop == .around, !isLeaving {
            if isNewPlace && replay == nil || map.move == nil { look() } else if let heading { map.turn(to: heading) }
        }
        turnSign()
        turnName()
    }

    private var spot: MapPoint? {
        guard let grid = map.grid else { return nil }
        return (here ?? lastEnd).map(grid.point)
    }

    private func findStreet() {
        street = here.flatMap { here in
            map.streets.flatMap { try? $0.street(near: $0.grid.point(here)) }
        }.map { ($0.name, $0.street) }
        turnName()
    }

    private func turnName() {
        guard let turn = street?.line.letters(widths: [40], gap: 80, isFlipped: false).first?.heading else { return }
        isNameFlipped = readsBackward(turn: turn - (heading ?? 0), was: isNameFlipped)
    }

    private func turnSign() {
        let goal = if let here, let target { bearing(from: here, to: target.place) - (heading ?? 0) } else { 0.0 }
        signTurn = turned(from: signTurn, to: goal)
    }

    // MARK: Where the map looks

    /// What the map should show now.
    private var seen: HomeCamera? {
        guard let spot else { return nil }
        var camera = HomeCamera(middle: spot, spot: Self.you, scale: Self.near, heading: heading ?? 0)
        if isLeaving {
            // Where the ride screen has you.
            camera.spot = .init(x: 201, y: 470)
            camera.scale = 0.6
        } else if isSearching {
            camera.spot = .init(x: 201, y: 440)
            camera.scale = Self.far
        } else if pull != nil {
            camera.scale = Self.far
        } else if let target, let here {
            // It's on the map too, unless it's more than 3 miles away.
            camera.scale = min(0.3, max(0.03, 165 / max(distance(from: here, to: target.place), 1)))
        } else if stop != .around, let fit = MapFit(rides.flatMap { $0.ridden.joined() }, width: 402, height: 500, margin: 26) {
            camera = HomeCamera(middle: fit.middle, spot: .init(x: 201, y: 425), scale: min(Self.near, max(fit.scale, 0.001)))
        }
        if let zoom { camera.scale = zoom }
        return camera
    }

    private func look(over seconds: Double = HomeModel.glide) {
        guard let seen, let spot else { return }
        replay = nil
        map.standbys = [(.quiet, spot, Self.far), (.roads, spot, Self.near)]
        // Not all the way across the map from where you were last time.
        let isFar = map.camera.map { hypot($0.middle.x - seen.middle.x, $0.middle.y - seen.middle.y) > 30_000 } ?? true
        if isFar || reduceMotion || seconds == 0 { map.jump(to: seen) } else { map.glide(to: seen, over: seconds) }
        map.show(
            isSearching || pull != nil || target != nil ? .quiet
                : stop == .lastWeek ? .week(1) : stop == .weekBefore ? .week(2) : .roads
        )
        turnSign()
    }

    /// The map isn't where it is by itself.
    var isMoved: Bool { !isOnYou || stop != .around || zoom != nil }

    func backToMe() {
        isOnYou = true
        zoom = nil
        stop = .around
        look()
    }

    /// By how many stops the miles were flicked.
    func flick(by step: Int) {
        guard !rides.isEmpty else { return }
        target = nil
        isOnYou = true
        zoom = nil
        stop = Stop(rawValue: (stop.rawValue + step + Stop.allCases.count) % Stop.allCases.count)!
        look()
    }

    func dragged(from camera: HomeCamera, by move: CGSize) {
        isOnYou = false
        map.jump(to: camera.dragged(x: move.width, y: move.height))
    }

    /// While the map is on you it stays there and goes on turning. Otherwise it zooms around your fingers.
    func pinched(from camera: HomeCamera, by factor: Double, around fingers: CGPoint) {
        guard pull == nil, !isLeaving else { return }
        if isOnYou, stop == .around {
            zoom = camera.zoomed(by: factor, around: camera.spot, within: Self.zooms).scale
            if let seen { map.jump(to: seen) }
        } else {
            isOnYou = false
            map.jump(to: camera.zoomed(by: factor, around: .init(x: fingers.x, y: fingers.y), within: Self.zooms))
        }
    }

    func letGo(at speed: CGSize) {
        guard !reduceMotion else { return }
        map.coast(x: speed.width, y: speed.height)
    }

    // MARK: Places

    /// Home and the places you keep, but not the one you're at.
    var offered: [KeptPlace] { places.away(from: here) }

    func search(_ isOn: Bool) {
        isSearching = isOn
        target = nil
        isOnYou = true
        zoom = nil
        stop = .around
        look()
    }

    func choose(_ new: Target?) {
        target = new
        isSearching = false
        isOnYou = true
        zoom = nil
        stop = .around
        look()
    }

    // MARK: The arrow

    /// Where the arrow is in the sign. It moves over for a place's name.
    var signPose: ArrowPose {
        ArrowPose(
            point: .init(x: signFrame.minX + StartSign.arrow(hasPlace: target != nil), y: signFrame.midY),
            turn: signTurn, size: StartSign.arrowSize
        )
    }

    func pulled(to finger: CGPoint) {
        guard here != nil else { return }
        if pull == nil {
            pull = Pull(start: MovingMap.now, finger: finger)
            target = nil
            isOnYou = true
            zoom = nil
            stop = .around
            look()
            // The map zooms out under a finger that lies still.
            Task {
                try? await Task.sleep(for: .seconds(Self.glide))
                readArrow()
            }
        }
        pull?.finger = finger
        readArrow()
    }

    /// Above your finger, so you see where it points. Close to a place you keep, it snaps there.
    func tip(on camera: HomeCamera) -> (point: HomeCamera.Point, place: KeptPlace?) {
        let finger = pull?.finger ?? .zero, tip = HomeCamera.Point(x: finger.x, y: finger.y - 44)
        for place in offered {
            guard let foot = plate(for: place.target, on: camera)?.foot, hypot(foot.x - tip.x, foot.y - tip.y) < 34 else { continue }
            return (foot, place)
        }
        return (tip, nil)
    }

    private func readArrow() {
        guard pull != nil, let camera = map.camera, let grid = map.grid else { return }
        let (point, kept) = tip(on: camera)
        let place = camera.place(at: point)
        // Without a street near it, it's still a place.
        let name = (try? map.streets?.streetName(near: place)) ?? "This spot"
        pull?.target = kept?.target ?? Target(name: name, place: grid.place(place))
    }

    /// `isMeant` is false when iOS took the finger away, for a phone call for example.
    func letGoOfArrow(isMeant: Bool = true) {
        guard let pull, let camera = map.camera else { return }
        let from = arrow(at: MovingMap.now, on: camera)
        // Back at the sign means never mind.
        target = isMeant && pull.finger.y <= signFrame.minY - 13 ? pull.target : nil
        self.pull = nil
        look()
        if let from { fly(from: from, isToYou: false, over: 0.46) }
    }

    private func fly(from: ArrowPose, isToYou: Bool, over seconds: Double) {
        guard !reduceMotion else { return }
        flight = Flight(path: ArrowFlight(from: from, start: MovingMap.now, length: seconds), isToYou: isToYou)
        map.run(for: seconds)
        guard !isToYou else { return }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if flight?.isToYou == false { flight = nil }
        }
    }

    /// Where the arrow is while it's out of its sign.
    func arrow(at time: Double, on camera: HomeCamera) -> ArrowPose? {
        guard let spot else { return nil }
        let you = camera.point(spot)
        if let pull {
            let tip = tip(on: camera).point
            let turn = tip == you ? 0 : atan2(tip.x - you.x, you.y - tip.y) * 180 / .pi
            // It comes out of the sign, rather than jumping under your finger.
            let out = reduceMotion ? 1 : settling((time - pull.start) / 0.2), sign = signPose.point
            return ArrowPose(
                point: .init(x: sign.x + (tip.x - sign.x) * out, y: sign.y + (tip.y - sign.y) * out), turn: turn, size: 1.5
            )
        }
        guard let flight else { return nil }
        return flight.path.pose(at: time, to: flight.isToYou ? ArrowPose(point: you, turn: 0, size: 1.55) : signPose)
    }

    /// Starts a ride with `start`, which says whether it did. Then the arrow jumps out of the sign and lands
    /// on you, and the ride screen comes in over it.
    func leave(_ start: () -> Bool) {
        guard !reduceMotion, map.move != nil else {
            if start() { reset() }
            return
        }
        let from = signPose
        // Before the ride starts, because SwiftUI draws the two changes one after the other, and the ride
        // screen would flash. Nothing is on screen before both are done, so the recording doesn't wait.
        withAnimation(.settle(0.46)) {
            isLeaving = true
            isSearching = false
        }
        guard start() else { return isLeaving = false }
        target = nil
        stop = .around
        isOnYou = true
        zoom = nil
        look(over: 0.9)
        fly(from: from, isToYou: true, over: 0.76)
        Task {
            try? await Task.sleep(for: .seconds(0.42))
            withAnimation(.easeOut(duration: 0.3)) { rideShows = true }
            try? await Task.sleep(for: .seconds(0.5))
            reset()
        }
    }

    /// Back to how it opens, for after a ride. The pictures of the map make room.
    func reset() {
        isLeaving = false
        rideShows = false
        isSearching = false
        target = nil
        pull = nil
        flight = nil
        replay = nil
        stop = .around
        isOnYou = true
        zoom = nil
        map.forget()
        turnSign()
    }

    // MARK: On the map

    /// Under the words, and above the sign.
    static let edges = PlateSpot.Edges(left: 18, right: 384, top: 170, bottom: 650)

    func plate(for target: Target, on camera: HomeCamera) -> PlateSpot? {
        guard let spot, let grid = map.grid else { return nil }
        return PlateSpot(
            place: camera.point(grid.point(target.place)), you: camera.point(spot), width: PlaceSign.width(target.name),
            edges: Self.edges
        )
    }

    /// Your dot was tapped, so your rides ride out again.
    func rideAgain() {
        guard replay == nil, !reduceMotion, let camera = map.camera else { return }
        ringStart = MovingMap.now
        map.run(for: 0.7)
        // The newest are enough to look at.
        let again = rides.prefix(12).compactMap { RideAgain(Array($0.ridden.joined()), apart: 2 / camera.scale) }
        guard !again.isEmpty else { return }
        replay = Replay(start: .infinity, rides: again)
        let look = map.look
        map.show(.streets)
        // One that was cut short can still be waiting.
        replaying?.cancel()
        replaying = Task {
            await map.ready()
            // It can be over by now, if a ride has started.
            guard replay != nil, !Task.isCancelled else { return }
            replay = Replay(start: MovingMap.now, rides: again)
            map.run(for: Replay.length)
            try? await Task.sleep(for: .seconds(Replay.length))
            guard replay != nil, !Task.isCancelled else { return }
            if map.look == .streets { map.show(look) }
            await map.ready()
            replay = nil
        }
    }
}

extension KeptPlace {
    var target: HomeModel.Target { .init(name: name, place: place) }
}

extension Animation {
    /// Like `settling` in RideCore: off quickly, then slower and slower, with no bounce.
    static func settle(_ seconds: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: seconds) }
}
