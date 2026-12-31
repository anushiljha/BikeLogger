import Foundation
@testable import RideCore
import Testing

struct NearbyMapTests {
    private let here = MapPoint(x: 750, y: 750)

    /// Packed the way `tools/make_map.py` does, inside the square from 500 to 1000 m.
    private func bytes(_ point: (Int, Int)) -> [UInt8] {
        [point.0, point.1].flatMap { value in
            let steps = (value - 500) * 4
            return [UInt8(steps % 256), UInt8(steps / 256)]
        }
    }

    private func square(lines: [(isStreet: Bool, points: [(Int, Int)])] = [], signs: [(UInt8, UInt8, (Int, Int))] = []) -> MapSquare {
        MapSquare(
            id: 1001,
            lines: lines.flatMap { [$0.isStreet ? 1 : 0, UInt8($0.points.count), 0] + $0.points.flatMap(bytes) },
            signs: signs.flatMap { [$0.0, $0.1] + bytes($0.2) }
        )
    }

    private func isClose(_ a: NearbyMap.Point, _ b: NearbyMap.Point) -> Bool {
        hypot(a.x - b.x, a.y - b.y) < 0.6
    }

    @Test func aSquareReadsBack() {
        let square = square(lines: [(true, [(500, 510), (740, 999)])], signs: [(0, 45, (600, 700)), (1, 255, (610, 710))])
        #expect(square.lines.map(\.isStreet) == [true])
        #expect(square.lines[0].points == [MapPoint(x: 500, y: 510), MapPoint(x: 740, y: 999)])
        #expect(square.signs.map(\.kind) == [.stop, .light])
        #expect(square.signs.map(\.heading) == [90, nil])
        #expect(square.signs[1].point == MapPoint(x: 610, y: 710))
    }

    @Test func aBuildingCanReachOutOfItsSquare() {
        // -8 and -400 quarter meters, the way they are packed.
        let corner: [UInt8] = [248, 255, 112, 254]
        let square = MapSquare(id: 1001, lines: [], signs: [], buildings: [3, 0] + bytes((510, 500)) + bytes((510, 520)) + corner)
        #expect(square.buildings == [[MapPoint(x: 510, y: 500), MapPoint(x: 510, y: 520), MapPoint(x: 498, y: 400)]])
    }

    @Test func aBrokenSquareIsReadUpToTheBreak() {
        let whole: [UInt8] = [1, 2, 0] + bytes((500, 500)) + bytes((600, 600))
        let square = MapSquare(id: 1001, lines: whole + [1, 200, 0, 4], signs: [0, 255, 1], buildings: Array(whole.dropFirst()) + [9])
        #expect(square.lines.count == 1)
        #expect(square.signs.isEmpty)
        #expect(square.buildings.count == 1)
    }

    @Test func squaresAroundAnEdge() {
        #expect(MapGrid.squares(within: 150, of: MapPoint(x: 750, y: 750)) == [1001])
        #expect(MapGrid.squares(within: 150, of: MapPoint(x: 990, y: 990)) == [1001, 1002, 2001, 2002])
        #expect(MapGrid.squares(within: 150, of: MapPoint(x: 10, y: 10)) == [0])
    }

    /// A street 60 m ahead, whichever way that is, is a level line 40 points above you.
    @Test("You always ride up", arguments: [
        (0.0, [(700, 810), (800, 810)]), (90, [(810, 800), (810, 700)]),
        (180, [(800, 690), (700, 690)]), (270, [(690, 700), (690, 800)]),
    ] as [(Double, [(Int, Int)])])
    func aheadIsUp(heading: Double, street: [(Int, Int)]) throws {
        let map = NearbyMap(around: here, heading: heading, squares: [square(lines: [(true, street)])], route: [])
        let line = try #require(map.lines.first { $0.kind == .street })
        #expect(isClose(line.points[0], .init(x: 86 - 100 / 3, y: 76)))
        #expect(isClose(line.points[1], .init(x: 86 + 100 / 3, y: 76)))
    }

    @Test func aLongRoadIsCutAtTheEdges() throws {
        let map = NearbyMap(around: here, heading: 0, squares: [square(lines: [(false, [(500, 750), (999, 750)])])], route: [])
        let line = try #require(map.lines.first)
        #expect(line.kind == .path)
        #expect(line.points.count == 2)
        #expect(isClose(line.points[0], .init(x: -6, y: 116)) && isClose(line.points[1], .init(x: 178, y: 116)))
    }

    @Test func aRoadRiddenOutAndBackKeepsItsFarEnd() throws {
        let out = (0...10).map { MapPoint(x: 750, y: 750 + Double($0) * 6) }
        let map = NearbyMap(around: here, heading: 0, squares: [], route: out + out.reversed())
        let line = try #require(map.lines.first)
        #expect(line.points.count == 3)
        #expect(isClose(line.points[1], .init(x: 86, y: 76)))
    }

    @Test func aStopSignIsBesideTheRoadAndOnlyForYou() {
        // For someone riding north, east, and an unknown way.
        let square = square(signs: [(0, 0, (750, 810)), (0, 45, (720, 810)), (0, 255, (750, 780))])
        let map = NearbyMap(around: here, heading: 0, squares: [square], route: [])
        #expect(map.signs.map(\.point) == [.init(x: 108, y: 76), .init(x: 108, y: 96)])
        #expect(map.signs.map(\.angle) == [0, 0])
    }

    @Test func aSignThatDoesNotFitIsLeftOut() {
        let square = square(signs: [(1, 255, (750, 715))])
        #expect(NearbyMap(around: here, heading: 0, squares: [square], route: []).signs.count == 1)
        #expect(NearbyMap(around: here, heading: 0, squares: [square], route: []).signs.allSatisfy { $0.point.y <= 143 })
        let lower = self.square(signs: [(1, 255, (750, 705))])
        #expect(NearbyMap(around: here, heading: 0, squares: [lower], route: []).signs.isEmpty)
    }

    @Test func aCrossingTurnsWithItsRoad() throws {
        let map = NearbyMap(around: here, heading: 30, squares: [square(signs: [(2, 45, (750, 750))])], route: [])
        let sign = try #require(map.signs.first)
        #expect(sign.kind == .crossing)
        #expect(sign.angle == 60)
        #expect(isClose(sign.point, NearbyMap.you))
    }

    @Test func packingChangesNothingYouCouldSee() {
        let square = square(
            lines: [(true, [(660, 700), (750, 760), (820, 850)]), (false, [(760, 700), (700, 800)])],
            signs: [(1, 255, (770, 790)), (2, 60, (720, 780))]
        )
        let route = (0...400).map { MapPoint(x: 750 + 40 * sin(Double($0)), y: 350 + Double($0)) }
        let map = NearbyMap(around: here, heading: 20, squares: [square], route: route)
        let copy = NearbyMap(packed: map.packed)
        #expect(copy.signs.map(\.kind) == map.signs.map(\.kind))
        #expect(zip(copy.signs, map.signs).allSatisfy { isClose($0.point, $1.point) && abs($0.angle - $1.angle) <= 2 })
        for kind in [NearbyMap.Line.Kind.path, .street] {
            let before = map.lines.filter { $0.kind == kind }.flatMap(\.points)
            let after = copy.lines.filter { $0.kind == kind }.flatMap(\.points)
            #expect(before.count == after.count && zip(before, after).allSatisfy(isClose))
        }
    }

    @Test func aCrowdedMapStillFits() {
        let grid = (0..<200).map { (isStreet: $0 % 2 == 0, points: [(600 + $0, 600), (640, 700 + $0 / 2), (700 + $0, 900)]) }
        let map = NearbyMap(around: here, heading: 0, squares: [square(lines: grid)], route: [])
        #expect(map.packed.count <= NearbyMap.mostBytes)
        // The streets matter more than the paths.
        #expect(NearbyMap(packed: map.packed).lines.filter { $0.kind == .street }.count == 100)
    }
}
