import RideCore
import SwiftUI

/// Sets Home or another place you keep: move the map until the pin is there. It's the app's own map, so nobody
/// is told where you live.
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
    @State private var dragStart: HomeCamera?
    /// How far the finger had moved by then, such as during a pinch.
    @State private var movedBefore = CGSize.zero
    /// Goes back by itself, also when a call takes the fingers away.
    @GestureState private var isTouching = false
    @State private var isPinching = false
    @State private var isNaming = false
    @State private var name = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
            .background(Color(.page))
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
        return street.map { "Move the map until the pin is there. It's by \($0) now." } ?? "Move the map until the pin is there."
    }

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
        .gesture(drag.simultaneously(with: pinch).updating($isTouching) { _, isTouching, _ in isTouching = true })
        .onChange(of: isTouching) {
            guard !isTouching else { return }
            dragStart = nil
            isPinching = false
        }
        .ignoresSafeArea(edges: .top)
        .onChange(of: colorScheme, initial: true) { map.use(isDark: colorScheme == .dark) }
        .accessibilityElement()
        .accessibilityLabel(street.map { "A map with a pin by \($0)" } ?? "A map with a pin")
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { finger in
                guard !isPinching else { return }
                if dragStart == nil { (dragStart, movedBefore) = (map.camera, finger.translation) }
                if let dragStart {
                    map.jump(to: dragStart.dragged(
                        x: finger.translation.width - movedBefore.width, y: finger.translation.height - movedBefore.height
                    ))
                }
                readStreet()
            }
            .onEnded { finger in
                if !isPinching { map.coast(x: finger.velocity.width, y: finger.velocity.height) }
                dragStart = nil
                readStreet()
            }
    }

    /// Around the pin.
    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { fingers in
                let start = isPinching ? dragStart : map.camera
                isPinching = true
                dragStart = start
                guard var camera = start else { return }
                camera.scale = min(max(camera.scale * fingers.magnification, Self.scales.lowerBound), Self.scales.upperBound)
                map.jump(to: camera)
            }
            .onEnded { _ in
                isPinching = false
                dragStart = nil
            }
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
