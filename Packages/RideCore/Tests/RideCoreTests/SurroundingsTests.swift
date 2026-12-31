import RideCore
import Testing

struct SurroundingsTests {
    private let here = MapPoint(x: 750, y: 750)

    /// Packed the way `tools/make_map.py` does, inside the square from 500 to 1000 m.
    private func bytes(_ x: Int, _ y: Int) -> [UInt8] {
        [x, y].flatMap { value -> [UInt8] in
            let steps = (value - 500) * 4
            return [UInt8(steps % 256), UInt8(steps / 256)]
        }
    }

    @Test func streetsAndPathsAreKeptApart() {
        let lines: [[UInt8]] = [
            [1, 2, 0], bytes(700, 700), bytes(800, 800),
            [0, 2, 0], bytes(700, 720), bytes(800, 720),
            [1, 2, 0], bytes(510, 510), bytes(560, 510),
        ]
        let square = MapSquare(id: 1001, lines: lines.flatMap(\.self), signs: [])
        let map = Surroundings(around: here, heading: 0, squares: [square], route: [])
        // The second street is too far away.
        #expect(map.streets == [[MapPoint(x: 700, y: 700), MapPoint(x: 800, y: 800)]])
        #expect(map.paths == [[MapPoint(x: 700, y: 720), MapPoint(x: 800, y: 720)]])
    }

    @Test func aRouteThatLeavesAndComesBackIsTwoStretches() {
        let route = [
            MapPoint(x: 740, y: 750), MapPoint(x: 740, y: 900), MapPoint(x: 740, y: 1000), MapPoint(x: 1000, y: 1000),
            MapPoint(x: 1000, y: 750), MapPoint(x: 900, y: 750), here,
        ]
        let map = Surroundings(around: here, heading: 0, squares: [], route: route)
        #expect(map.route == [Array(route[0...2]), Array(route[4...6])])
    }

    @Test func aRoadThatOnlyPassesThroughIsKept() {
        let road = [MapPoint(x: 0, y: 760), MapPoint(x: 2000, y: 760)]
        #expect(Surroundings(around: here, heading: 0, squares: [], route: road).route == [road])
    }

    @Test func anOutlineIsWholeIfAnyOfItIsNear() {
        // One reaches in from too far away, one is around you, and one is too far away.
        let outlines: [[UInt8]] = [
            [3, 0], bytes(910, 750), bytes(990, 750), bytes(990, 800),
            [4, 0], bytes(510, 510), bytes(990, 510), bytes(990, 990), bytes(510, 990),
            [3, 0], bytes(920, 750), bytes(990, 750), bytes(990, 800),
        ]
        let square = MapSquare(id: 1001, lines: [], signs: [], buildings: outlines.flatMap(\.self), water: outlines[4...8].flatMap(\.self))
        let near = Surroundings(around: here, heading: 0, squares: [square], route: [])
        #expect(near.buildings == Array(square.buildings[0...1]))
        #expect(near.water == square.water && near.water.count == 1)
        #expect(near.parks.isEmpty)
    }

    @Test func onlySignsNearbyAndForYou() {
        // Stop signs for riding north and east, a light, one too far away, and a crossing.
        let signs: [[UInt8]] = [
            [0, 0], bytes(750, 800), [0, 45], bytes(760, 800), [1, 255], bytes(750, 850),
            [1, 255], bytes(750, 890), [2, 45], bytes(750, 780),
        ]
        let square = MapSquare(id: 1001, lines: [], signs: signs.flatMap(\.self))
        let north = Surroundings(around: here, heading: 0, squares: [square], route: [])
        #expect(north.signs.map(\.point) == [MapPoint(x: 750, y: 800), MapPoint(x: 750, y: 850)])
        #expect(north.crossings.map(\.point) == [MapPoint(x: 750, y: 780)])
        let east = Surroundings(around: here, heading: 90, squares: [square], route: [])
        #expect(east.signs.map(\.point) == [MapPoint(x: 760, y: 800), MapPoint(x: 750, y: 850)])
    }
}
