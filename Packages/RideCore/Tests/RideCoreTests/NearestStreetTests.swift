@testable import RideCore
import Testing

struct NearestStreetTests {
    /// Square 0, packed the way `tools/make_map.py` does it: a name of 0 is none.
    private func square(_ lines: [(name: UInt8, points: [(Int, Int)])]) -> MapSquare {
        var lineBytes: [UInt8] = [], names: [UInt8] = []
        for line in lines {
            lineBytes += [1, UInt8(line.points.count), 0]
            for value in line.points.flatMap({ [$0.0 * 4, $0.1 * 4] }) {
                lineBytes += [UInt8(value % 256), UInt8(value / 256)]
            }
            names += [line.name, 0]
        }
        return MapSquare(id: 0, lines: lineBytes, names: names, signs: [])
    }

    @Test func eachLineHasItsOwnName() {
        #expect(square([(2, [(0, 0), (10, 0)]), (0, [(0, 9), (10, 9)]), (1, [(0, 5), (10, 5)])]).lines.map(\.name) == [2, nil, 1])
    }

    @Test func aMapFromBeforeTheNamesHasNone() {
        let old = MapSquare(id: 0, lines: [1, 2, 0, 0, 0, 0, 0, 40, 0, 0, 0], signs: [])
        #expect(old.lines.map(\.name) == [nil])
        #expect([old].namedLine(near: MapPoint(x: 5, y: 0), within: 100) == nil)
    }

    @Test func theNearestStreetIsMeasuredToItsLineAndNotItsCorners() {
        // The long one's corners are far away, but it passes 20 m from you.
        let squares = [square([(1, [(0, 100), (400, 100)])]), square([(2, [(200, 160), (200, 200)])])]
        #expect(squares.namedLine(near: MapPoint(x: 200, y: 120), within: 100)?.name == 1)
        #expect(squares.namedLine(near: MapPoint(x: 200, y: 150), within: 100)?.name == 2)
    }

    @Test func aNearerPathWithoutANameDoesNotCount() {
        let squares = [square([(0, [(0, 100), (400, 100)]), (3, [(0, 110), (400, 110)])])]
        #expect(squares.namedLine(near: MapPoint(x: 200, y: 100), within: 100)?.name == 3)
    }

    @Test func aStreetTooFarAwayIsNotYours() {
        let squares = [square([(1, [(0, 100), (100, 100)])])]
        #expect(squares.namedLine(near: MapPoint(x: 130, y: 140), within: 50)?.name == 1)
        #expect(squares.namedLine(near: MapPoint(x: 130, y: 140), within: 49)?.name == nil)
    }
}
