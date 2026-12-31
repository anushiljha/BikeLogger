import MapKit
import RideCore
import SwiftUI

/// Where to look for bike routes to.
enum Destination: Hashable {
    /// From Apple's search. It has no place yet, only its words.
    case found(MKLocalSearchCompletion)
    /// From Home's map.
    case target(HomeModel.Target)

    var name: String {
        switch self {
        case .found(let words): words.title
        case .target(let target): target.name
        }
    }

    /// Apple isn't told what a place from Home's map is called.
    func find() async throws -> MKMapItem? {
        switch self {
        case .found(let words):
            try await MKLocalSearch(request: MKLocalSearch.Request(completion: words)).start().mapItems.first
        case .target(let target):
            MKMapItem(location: CLLocation(latitude: target.place.latitude, longitude: target.place.longitude), address: nil)
        }
    }
}

/// Apple's bike routes to a place. You pick one and start.
struct RoutesView: View {
    let destination: Destination
    let recorder: RideRecorder
    let guide: RideGuide
    @State private var place: MKMapItem?
    @State private var routes: [BikeRoute] = []
    @State private var picked = 0
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            map
            VStack(alignment: .leading, spacing: 0) {
                Text(destination.name).font(.heading).foregroundStyle(Color(.ink)).padding(.bottom, 4)
                if let problem = problem ?? recorder.problem {
                    Text(problem).font(.reading).foregroundStyle(Color(.warn))
                    if routes.isEmpty {
                        Button("Try again") { Task { await find() } }.font(.strong).padding(.top, 12)
                    }
                } else if routes.isEmpty {
                    Text("Looking for bike routes").font(.reading).foregroundStyle(Color(.inkSoft))
                }
                ForEach(routes.indices, id: \.self) { row(for: $0) }
                if !routes.isEmpty {
                    Button(action: start) { StartSign() }
                        .buttonStyle(.plain)
                        .disabled(!recorder.canStart)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .background(Color(.page))
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { await find() }
    }

    private var map: some View {
        Map {
            // The picked one last, so it's on top.
            ForEach(routes.indices.sorted { $1 == picked && $0 != picked }, id: \.self) { index in
                MapPolyline(coordinates: routes[index].directions.line.map { CLLocationCoordinate2D($0) })
                    .stroke(Color(index == picked ? .wayThere : .wayBehind), style: .way(6))
            }
            if let place { DestinationPin(name: destination.name, place: place) }
            UserAnnotation()
        }
        .mapStyle(.bikeRoute)
        // The pin stands up from the end of the line.
        .safeAreaPadding(EdgeInsets(top: 60, leading: 30, bottom: 20, trailing: 30))
        .frame(minHeight: 220, maxHeight: .infinity)
        .ignoresSafeArea(edges: .top)
    }

    private func row(for index: Int) -> some View {
        let route = routes[index], length = Duration.seconds(max(60, route.seconds))
        return Button { picked = index } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))), \(milesText(route.directions.meters)) miles")
                        .font(.strong).foregroundStyle(Color(.ink))
                    if !route.notes.isEmpty {
                        Text(route.notes).font(.reading).foregroundStyle(Color(.inkSoft))
                    }
                }
                // Two routes can differ only at the end of their notes.
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if index == picked { Image(systemName: "checkmark").font(.strong).foregroundStyle(Color(.ink)) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .contentShape(.rect)
            .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(index == picked ? .isSelected : [])
    }

    private func find() async {
        problem = nil
        do {
            guard let place = try await destination.find() else {
                problem = "Apple Maps couldn't find that place."
                return
            }
            self.place = place
            routes = try await BikeRoute.find(to: place)
            if routes.isEmpty { problem = "Apple Maps has no bike route there." }
        } catch {
            guard !Task.isCancelled else { return }
            problem = "Couldn't get a route. \(error.localizedDescription)"
        }
    }

    private func start() {
        guard let place else { return }
        guide.start(routes[picked], to: place, name: destination.name)
        recorder.start()
        if recorder.ride == nil { guide.end() }
    }
}

/// Where you're going.
struct DestinationPin: MapContent {
    let name: String
    let place: MKMapItem

    var body: some MapContent {
        Annotation(name, coordinate: place.location.coordinate, anchor: .bottom) {
            Pin()
                .fill(Color(.ink), style: FillStyle(eoFill: true))
                .background { Pin().stroke(Color(.card), lineWidth: 5) }
                .background { Circle().fill(Color(.card)).frame(width: 14).offset(y: -7) }
                .frame(width: 30, height: 42)
        }
        .annotationTitles(.hidden)
    }
}

/// A pin with a hole in its head.
nonisolated struct Pin: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn 32 wide and 47 high.
        let scale = min(rect.width / 32, rect.height / 47)
        return Path { path in
            path.move(to: CGPoint(x: 16, y: 47))
            path.addCurve(to: CGPoint(x: 0, y: 16), control1: CGPoint(x: 12, y: 36), control2: CGPoint(x: 0, y: 30))
            path.addArc(
                center: CGPoint(x: 16, y: 16), radius: 16, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false
            )
            path.addCurve(to: CGPoint(x: 16, y: 47), control1: CGPoint(x: 32, y: 30), control2: CGPoint(x: 20, y: 36))
            path.closeSubpath()
            path.addEllipse(in: CGRect(x: 10, y: 10, width: 12, height: 12))
        }
        .applying(
            CGAffineTransform(translationX: rect.midX - 16 * scale, y: rect.midY - 23.5 * scale).scaledBy(x: scale, y: scale)
        )
    }
}

extension MapStyle {
    /// Quieter than usual, so the route stands out.
    static var bikeRoute: MapStyle { .standard(emphasis: .muted, pointsOfInterest: .excludingAll) }
}

extension StrokeStyle {
    static func way(_ width: Double) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}
