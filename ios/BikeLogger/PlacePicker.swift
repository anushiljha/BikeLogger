import RideCore
import SwiftUI

/// Sets Home or another place you keep: search for it, and move the map until the pin is there. Both go by the
/// app's own map, so nobody is told where you live.
struct PlacePicker: View {
    enum Kind: Identifiable, Hashable {
        case home, new
        case other(KeptPlace)

        var id: Self { self }
    }

    private static let spot = HomeCamera.Point(x: 201, y: 340), scales = 0.05...1.5

    let kind: Kind
    let home: HomeModel
    @State private var map = MovingMap()
    @State private var street: String?
    @State private var isSearching = false
    @State private var typed = ""
    /// Nil if your PC hasn't sent a map with places yet.
    @State private var found: [FoundPlace]? = []
    @State private var isNaming = false
    @State private var name = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                // The keyboard covers the button, so that the map stays as it was.
                setting.ignoresSafeArea(.keyboard)
                if isSearching { results }
            }
            .background(Color(.page))
            .searchable(
                text: $typed, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Address, street or place"
            )
            .autocorrectionDisabled()
            .onChange(of: typed) { search() }
            .onChange(of: isSearching) { search() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .alert("What's this place called?", isPresented: $isNaming) {
            TextField("Work", text: $name)
            Button("Save") { keep(name.trimmingCharacters(in: .whitespaces)) }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .onAppear(perform: open)
    }

    private var setting: some View {
        VStack(spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 16) {
                Text(words).font(.reading).foregroundStyle(Color(.ink))
                Button {
                    if kind == .home { keep("Home") } else { isNaming = true }
                } label: {
                    Text(kind == .home ? "Home is here" : "Keep this place").font(.strong).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Color(.plate))
                .foregroundStyle(.white)
                .disabled(map.streets == nil || map.move == nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private var title: String {
        switch kind {
        case .home: "Home"
        case .new: "New place"
        case .other(let place): place.name
        }
    }

    private var words: String {
        if map.move == nil { return "The map needs to know where you are first. Open Home, and come back here." }
        if map.streets == nil { return "Your PC hasn't sent the map yet. Tap Sync now in Settings." }
        return street.map { "Search, or move the map until the pin is there. It's by \($0) now." }
            ?? "Search, or move the map until the pin is there."
    }

    // MARK: Search

    /// One letter would find half of the map.
    private var isTooShort: Bool { typed.count < 2 }

    private var results: some View {
        List(found ?? [], id: \.self) { place in
            Button { go(to: place) } label: { row(for: place) }.listRowBackground(Color(.page))
        }
        .listStyle(.plain)
        .background(Color(.page))
        .overlay {
            if found == nil {
                ContentUnavailableView(
                    "Search needs a new map", systemImage: "map", description: Text("Your PC hasn't sent it yet. Tap Sync now in Settings.")
                )
            } else if found == [], !isTooShort {
                ContentUnavailableView.search(text: typed)
            }
        }
    }

    private func row(for place: FoundPlace) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(place.name).font(.strong).foregroundStyle(Color(.ink))
                if !place.detail.isEmpty { Text(place.detail).font(.reading).foregroundStyle(Color(.inkSoft)) }
            }
            Spacer()
            if let here {
                Text("\(milesText(hypot(place.point.x - here.x, place.point.y - here.y))) mi")
                    .font(.reading).foregroundStyle(Color(.inkSoft)).monospacedDigit()
            }
        }
        .contentShape(.rect)
    }

    private var here: MapPoint? {
        guard let here = home.here, let grid = map.grid else { return nil }
        return grid.point(here)
    }

    private func search() {
        guard let streets = map.streets, let middle = here ?? map.move?.to.middle else { return found = nil }
        do { found = try streets.places(isTooShort ? "" : typed, near: middle) } catch { found = [] }
    }

    private func go(to place: FoundPlace) {
        map.jump(to: HomeCamera(middle: place.point, spot: Self.spot, scale: 0.6))
        // A street or an address says where it is, but not what you call it.
        if kind == .new { name = place.kind == .place ? place.name : "" }
        typed = ""
        isSearching = false
        readStreet()
    }

    // MARK: The map

    private var picture: some View {
        TimelineView(.animation(paused: !map.isMoving)) { timeline in
            ZStack(alignment: .topLeading) {
                Color(.page)
                if let camera = map.move?.camera(at: map.time(timeline.date)) {
                    MapPictures(map: map, camera: camera)
                    Pin()
                        .fill(Color(.ink), style: FillStyle(eoFill: true))
                        .background { Pin().stroke(Color(.card), lineWidth: 5) }
                        .frame(width: 30, height: 42)
                        .position(x: Self.spot.x, y: Self.spot.y - 21)
                }
            }
        }
        .clipped()
        .contentShape(.rect)
        .modifier(MapTouches(map: map, dragged: dragged, pinched: pinched, letGo: letGo))
        .ignoresSafeArea(edges: .top)
        .onChange(of: colorScheme, initial: true) { map.use(isDark: colorScheme == .dark) }
        .accessibilityElement()
        .accessibilityLabel(street.map { "A map with a pin by \($0)" } ?? "A map with a pin")
    }

    private func dragged(from camera: HomeCamera, by way: CGSize) {
        map.jump(to: camera.dragged(x: way.width, y: way.height))
        readStreet()
    }

    /// Around the pin.
    private func pinched(from camera: HomeCamera, by factor: Double, around _: CGPoint) {
        map.jump(to: camera.zoomed(by: factor, around: Self.spot, within: Self.scales))
    }

    private func letGo(at speed: CGSize) {
        map.coast(x: speed.width, y: speed.height)
        readStreet()
    }

    private func open() {
        var start = home.here
        if case .home = kind, let place = home.places.home { start = place.place }
        if case .other(let place) = kind { (start, name) = (place.place, place.name) }
        guard let start else { return }
        map.readFile(around: start)
        guard let grid = map.grid else { return }
        map.jump(to: HomeCamera(middle: grid.point(start), spot: Self.spot, scale: 0.6))
        readStreet()
    }

    /// Where the pin will be once the map has stopped.
    private func readStreet() {
        street = map.move.flatMap { try? map.streets?.streetName(near: $0.to.middle) }
    }

    private func keep(_ name: String) {
        guard let middle = map.move?.to.middle, let grid = map.grid else { return }
        let place = grid.place(middle)
        switch kind {
        case .home: home.places.home = KeptPlace(name: name, at: place)
        case .new: home.places.others.append(KeptPlace(name: name, at: place))
        case .other(let old):
            guard let index = home.places.others.firstIndex(where: { $0.id == old.id }) else { return }
            home.places.others[index] = KeptPlace(id: old.id, name: name, at: place)
        }
        dismiss()
    }
}
