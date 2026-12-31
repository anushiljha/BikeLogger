import MapKit
import RideCore
import SwiftUI

/// Apple's map with the way to go, turned so that you ride up, or the whole route.
struct GuideMap: View {
    static let height = 572.0
    /// How far down the screen you are: low, so most of the map is the road ahead.
    private static let you = 452.0

    let recorder: RideRecorder
    let guide: RideGuide
    let isWholeRoute: Bool
    @State private var camera = MapCameraPosition.automatic
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            MapPolyline(coordinates: behind.map { CLLocationCoordinate2D($0) }).stroke(Color(.wayBehind), style: .way(6))
            if let follower = guide.follower, !follower.hasLeft, !follower.isThere {
                MapPolyline(coordinates: follower.directions.rest(from: follower.meters).map { CLLocationCoordinate2D($0) })
                    .stroke(Color(.wayThere), style: .way(9))
            }
            if let place = guide.place { DestinationPin(place: place) }
            if isWholeRoute, let here = recorder.track.here {
                Annotation("You", coordinate: CLLocationCoordinate2D(here)) {
                    you.rotationEffect(.degrees(recorder.track.heading ?? 0))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        // The map puts its middle in the middle of what's left, which is where you are.
        .safeAreaPadding(isWholeRoute
            ? EdgeInsets(top: 230, leading: 40, bottom: 80, trailing: 40)
            : EdgeInsets(top: 2 * Self.you - Self.height, leading: 0, bottom: 0, trailing: 0))
        .overlay(alignment: .top) {
            if !isWholeRoute { you.offset(y: Self.you - 19) }
        }
        .frame(height: Self.height)
        .allowsHitTesting(false)
        .onAppear { look(isMoving: false) }
        .onChange(of: recorder.track.here) { rode() }
        .onChange(of: scenePhase) { rode() }
        .onChange(of: isWholeRoute) { look(isMoving: true) }
    }

    /// The way you came. While you ride, what's off the screen is left out.
    private var behind: [Place] {
        let route = isWholeRoute ? recorder.track.route : recorder.track.route.suffix(100)
        return route + [recorder.track.here].compactMap(\.self)
    }

    private var you: some View {
        Arrow()
            .fill(Color(.ink))
            .background { Arrow().stroke(Color(.page), style: StrokeStyle(lineWidth: 8, lineJoin: .round)) }
            .frame(width: 32.2, height: 38)
    }

    private func rode() {
        // Nobody sees it while the phone is locked.
        guard scenePhase != .background, let here = recorder.track.here else { return }
        guide.rode(to: here)
        if !isWholeRoute { look(isMoving: true) }
    }

    private func look(isMoving: Bool) {
        guard let follower = guide.follower else { return }
        let line = follower.directions.line
        withAnimation(!isMoving || reduceMotion ? nil : .linear(duration: 1)) {
            if isWholeRoute {
                let places = line + behind
                camera = .rect(places.map { MKMapRect(origin: MKMapPoint(CLLocationCoordinate2D($0)), size: MKMapSize()) }
                    .reduce(MKMapRect.null) { $0.union($1) })
            } else {
                camera = .camera(MapCamera(
                    centerCoordinate: CLLocationCoordinate2D(recorder.track.here ?? line[0]), distance: 600,
                    heading: recorder.track.heading ?? follower.directions.heading(at: follower.meters),
                    // Enough for buildings to stand up a little.
                    pitch: 30
                ))
            }
        }
    }
}

/// The next turn, as on a sign over the road.
struct TurnSign: View {
    let guide: RideGuide
    let isWholeRoute: Bool

    var body: some View {
        if let follower = guide.follower {
            let turn = follower.turn, distance = turnDistanceText(turn.meters - follower.meters)
            if follower.isThere {
                sign("You’re there", guide.name) { pin }
            } else if follower.hasLeft {
                sign("New route", guide.hasNoSignal ? "Waiting for signal" : "Coming in a moment") {
                    Arrow().frame(width: 38, height: 46)
                }
            } else if isWholeRoute {
                sign(guide.name, "There at \(guide.arrival.formatted(date: .omitted, time: .shortened))") { pin }
            } else if turn.kind == .there {
                sign(distance, guide.name) { pin }
            } else {
                sign(distance, turn.words) { Image(systemName: turn.symbol).font(.system(size: 46, weight: .heavy)) }
            }
        }
    }

    private var pin: some View { Pin().fill(style: FillStyle(eoFill: true)).frame(width: 37, height: 54) }

    private func sign(_ title: String, _ line: String, @ViewBuilder symbol: () -> some View) -> some View {
        HStack(spacing: 16) {
            symbol().frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.custom("FunnelDisplay-ExtraBold", fixedSize: 36))
                    .lineLimit(1)
                Text(line)
                    .font(.custom("FunnelSans-Bold", fixedSize: 20))
                    .lineLimit(2)
            }
            .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Self.words)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: 102)
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(Self.words.opacity(0.55), lineWidth: 2) }
        .padding(5)
        .background(Color(.plate), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private static let words = Color(red: 0.957, green: 0.965, blue: 0.98)
}

private extension Directions.Turn {
    var symbol: String {
        switch kind {
        case .left: "arrow.turn.up.left"
        case .slightLeft: "arrow.up.left"
        case .straight, .there: "arrow.up"
        case .slightRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .back: "arrow.uturn.down"
        }
    }
}
