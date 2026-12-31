import Persistence
import RideCore
import SwiftUI

/// The streets around you, turned the way you face, and the sign that starts a ride.
struct HomeView: View {
    let home: HomeModel
    let recorder: RideRecorder
    let guide: RideGuide
    let rides: [PastRide]
    @State private var path: [Destination] = []
    /// Not while another tab or the routes are in front of it.
    @State private var isVisible = false
    @State private var isPressed = false
    @State private var isPulling = false
    /// Goes back by itself, also when a call takes the finger away and nothing says that the gesture ended.
    @GestureState private var isTouching = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                HomeMap(home: home).ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    top
                    Spacer()
                    sign.frame(maxWidth: .infinity)
                }
                .padding(.bottom, 20)
                LooseArrow(home: home).ignoresSafeArea()
            }
            // The keyboard covers the sign and the tabs.
            .ignoresSafeArea(.keyboard)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(home.isLeaving ? .hidden : .automatic, for: .tabBar)
            .navigationDestination(for: Destination.self) { RoutesView(destination: $0, recorder: recorder, guide: guide) }
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
        }
        .onChange(of: isVisible && scenePhase == .active, initial: true) { _, shows in home.show(shows) }
        // The whole tab goes away when a ride starts.
        .onDisappear { home.show(false) }
        .onChange(of: reduceMotion, initial: true) { home.reduceMotion = reduceMotion }
    }

    // MARK: Words

    private var top: some View {
        ZStack(alignment: .topTrailing) {
            if !home.isSearching {
                // Every second, because iOS doesn't tell SwiftUI when location is allowed.
                TimelineView(.periodic(from: .now, by: 1)) { _ in words }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                    .transition(.opacity)
            }
            if home.pull == nil, !home.isLeaving {
                HomeSearch(home: home) { path.append($0) }.padding(.top, -3).transition(.opacity)
            }
        }
        .padding(.horizontal, 24)
        .opacity(home.isLeaving ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: home.pull == nil)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            if recorder.isExporting {
                lines("Copying your rides", "You can start when the copy is ready.")
            } else if !recorder.canUseLocation {
                lines("Location is off", "A ride can't be recorded without it. Allow it for BikeLogger in the iPhone's Settings app.")
            } else if recorder.isFull {
                lines("No room for a new ride", "Too many are only on this phone. Open Settings and tap Sync now, and they go to your PC.")
            } else {
                heading(light)
                MilesByWeek(home: home, rides: rides)
            }
            if let problem = recorder.problem {
                Text(problem).font(.reading).foregroundStyle(Color(.warn))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func lines(_ title: String, _ line: String) -> some View {
        heading(title)
        Text(line).font(.reading).foregroundStyle(Color(.inkSoft))
    }

    /// In one line, beside the magnifier.
    private func heading(_ title: String) -> some View {
        Text(title).font(.heading).foregroundStyle(Color(.ink))
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.trailing, HomeSearch.size + 8)
    }

    private var light: String {
        guard let here = home.here, let daylight = Daylight(at: here, now: .now) else { return "Ready" }
        return "\(daylight.isLight ? "Daylight" : "Dark") until \(daylight.end.formatted(date: .omitted, time: .shortened))"
    }

    // MARK: The sign

    private var sign: some View {
        ZStack(alignment: .bottomTrailing) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                startSign.disabled(!recorder.canStart).opacity(recorder.canStart ? 1 : 0.4)
            }
            .frame(maxWidth: .infinity)
            if home.stop != .around || !home.isOnYou, home.here != nil, home.pull == nil, !home.isSearching {
                backToMe.padding(.trailing, 24).padding(.bottom, StartSign.height + 18).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: home.isOnYou && home.stop == .around)
        // The sign and the tabs slide away together.
        .offset(y: home.isLeaving ? 210 : 0)
    }

    private var startSign: some View {
        let target = home.pull?.target ?? home.target
        let miles = target.flatMap { to in home.here.map { milesText(distance(from: $0, to: to.place)) } }
        let place = target.flatMap { to in miles.map { (name: to.name, miles: $0) } }
        return StartSign(place: place, turn: home.signTurn, hasArrow: home.pull == nil && home.flight == nil)
            .animation(.settle(0.48), value: home.target)
            .animation(.settle(0.3), value: home.signTurn)
            .scaleEffect(isPressed ? 0.97 : 1)
            .animation(.settle(0.3), value: isPressed)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { home.signFrame = $0 }
            .gesture(tapOrPull)
            .onChange(of: isTouching) {
                guard !isTouching else { return }
                home.letGoOfArrow(isMeant: false)
                isPressed = false
                isPulling = false
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(place.map { "\($0.name). Start ride, \($0.miles) miles" } ?? "Start ride")
            .accessibilityAction { start() }
    }

    /// One gesture, so that starting to pull can't be taken for a tap.
    private var tapOrPull: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { finger in
                // Gloves and a phone on a handlebar aren't steady, so a tap can move this much.
                if hypot(finger.translation.width, finger.translation.height) > 16 { isPulling = true }
                isPressed = !isPulling
                if isPulling { home.pulled(to: finger.location) }
            }
            .onEnded { _ in
                if isPulling { home.letGoOfArrow() } else { start() }
                isPressed = false
                isPulling = false
            }
    }

    private func start() {
        guard recorder.canStart, !home.isLeaving else { return }
        if let target = home.target {
            path.append(.target(target))
            return
        }
        home.leave {
            recorder.start()
            return recorder.ride != nil
        }
    }

    private var backToMe: some View {
        Button { home.backToMe() } label: {
            Image(systemName: "location.north.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color(.ink))
                .frame(width: 48, height: 48)
                .background(Color(.card), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to me")
    }
}

/// The miles under the heading. Tap or flick them for all your roads and for the weeks before.
private struct MilesByWeek: View {
    private static let height = 30.0

    let home: HomeModel
    let rides: [PastRide]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(HomeModel.Stop.allCases, id: \.self) { stop in
                Text(words(for: stop)).font(.strong).foregroundStyle(Color(.ink)).lineLimit(1).frame(height: Self.height)
            }
        }
        .offset(y: -Self.height * Double(home.stop.rawValue))
        .animation(home.reduceMotion ? nil : .settle(0.46), value: home.stop)
        .frame(height: Self.height, alignment: .top)
        .clipped()
        .padding(.vertical, 7)
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onEnded { finger in
            // Down goes back up the list. Everything else goes on.
            home.flick(by: finger.translation.height > 12 ? -1 : 1)
        })
        .padding(.vertical, -7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words(for: home.stop))
        .accessibilityAdjustableAction { home.flick(by: $0 == .increment ? 1 : -1) }
    }

    private func words(for stop: HomeModel.Stop) -> String {
        switch stop {
        case .around: miles(weeksAgo: 0, "this week")
        case .allRoads: "All your roads"
        case .lastWeek: miles(weeksAgo: 1, "last week")
        case .weekBefore: miles(weeksAgo: 2, "2 weeks ago")
        }
    }

    private func miles(weeksAgo: Int, _ week: String) -> String {
        let rides = rides.filter { $0.weeksAgo == weeksAgo && $0.track.isRealRide }
        guard !rides.isEmpty else { return weeksAgo == 0 ? "No rides yet this week" : "No rides \(week)" }
        return "\(milesText(rides.reduce(0) { $0 + $1.track.meters })) miles \(week)"
    }
}
