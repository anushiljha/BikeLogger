import RideCore
import SwiftUI

/// One finger drags a map, two zoom it, and a tap is a tap. Home and the place picker both use it.
struct MapTouches: ViewModifier {
    let map: MovingMap
    /// Without it, every touch is a tap.
    var canMove = true
    /// A finger stops a map that is still gliding on, but not one that is on its way to you.
    var canStop = true
    /// From where the map was, and how far.
    let dragged: (HomeCamera, CGSize) -> Void
    /// From where the map was, how much, and around which point.
    let pinched: (HomeCamera, Double, CGPoint) -> Void
    /// How fast the finger was, in points a second.
    let letGo: (CGSize) -> Void
    var tapped: (CGPoint) -> Void = { _ in }

    @State private var start: HomeCamera?
    /// How far the finger had moved by then, such as during a pinch.
    @State private var movedBefore = CGSize.zero
    @State private var isDragging = false
    @State private var isPinching = false
    /// Lifting the last finger of a pinch isn't a tap.
    @State private var hasPinched = false
    /// Goes back by itself, also when a call takes the fingers away.
    @GestureState private var isTouching = false

    func body(content: Content) -> some View {
        content
            .gesture(drag.simultaneously(with: pinch))
            .onChange(of: isTouching) {
                guard !isTouching else { return }
                start = nil
                isDragging = false
                isPinching = false
                hasPinched = false
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { finger in
                guard !isPinching else { return }
                if start == nil {
                    (start, movedBefore) = (map.camera, finger.translation)
                    if canStop, let start { map.jump(to: start) }
                }
                let way = CGSize(
                    width: finger.translation.width - movedBefore.width, height: finger.translation.height - movedBefore.height
                )
                guard canMove, let start, isDragging || hypot(way.width, way.height) > 8 else { return }
                isDragging = true
                dragged(start, way)
            }
            .onEnded { finger in
                if isDragging { letGo(finger.velocity) } else if !hasPinched { tapped(finger.location) }
                start = nil
                isDragging = false
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { fingers in
                guard canMove else { return }
                if !isPinching {
                    isPinching = true
                    hasPinched = true
                    isDragging = false
                    start = map.camera
                }
                if let start { pinched(start, fingers.magnification, fingers.startLocation) }
            }
            .onEnded { _ in
                isPinching = false
                // A finger that stays goes on from here.
                start = nil
            }
    }
}
