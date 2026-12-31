import Foundation
@testable import RideCore
import Testing

struct NamedStreetTests {
    /// Square 0, packed the way `tools/make_map.py` does it.
    private func squares(_ lines: [(name: UInt8, points: [(Int, Int)])]) -> [MapSquare] {
        var lineBytes: [UInt8] = [], names: [UInt8] = []
        for line in lines {
            lineBytes += [1, UInt8(line.points.count), 0]
            for value in line.points.flatMap({ [$0.0 * 4, $0.1 * 4] }) {
                lineBytes += [UInt8(value % 256), UInt8(value / 256)]
            }
            names += [line.name, 0]
        }
        return [MapSquare(id: 0, lines: lineBytes, names: names, signs: [])]
    }

    @Test func thePiecesOfAStreetAreJoined() throws {
        // Yours is in the middle, and one of the others runs the other way around.
        let map = squares([
            (1, [(100, 100), (200, 100)]), (1, [(300, 100), (200, 100)]), (1, [(0, 100), (100, 100)]),
            // Across the corner, and one of another name.
            (1, [(300, 100), (300, 0)]), (2, [(300, 100), (400, 100)]),
        ])
        let street = try #require(map.namedStreet(near: MapPoint(x: 150, y: 110), within: 50))
        #expect(street.name == 1)
        #expect(street.line == [0, 100, 200, 300].map { MapPoint(x: $0, y: 100) })
        #expect(street.along == 150)
    }

    @Test func aStreetThatRunsInACircleEnds() throws {
        let circle = (0...12).map { step -> (Int, Int) in
            let angle = Double(step) * Double.pi / 6
            let x = 200 + 100 * cos(angle), y = 200 + 100 * sin(angle)
            return (Int(x), Int(y))
        }
        let map = squares([(1, Array(circle[0...6])), (1, Array(circle[6...12]))])
        let street = try #require(map.namedStreet(near: MapPoint(x: 200, y: 300), within: 50))
        #expect(street.line.count == 13)
    }

    @Test func noStreetHasNoName() {
        #expect(squares([(0, [(0, 0), (10, 0)])]).namedStreet(near: MapPoint(x: 5, y: 0), within: 100) == nil)
        #expect(squares([(1, [(0, 0), (10, 0)])]).namedStreet(near: MapPoint(x: 400, y: 0), within: 100) == nil)
    }

    @Test func theNameGoesWhereThereIsMoreStreet() throws {
        let map = squares([(1, [(0, 100), (400, 100)])])
        let ahead = try #require(map.namedStreet(near: MapPoint(x: 100, y: 100), within: 50))
        #expect(ahead.letters(widths: [10, 20], gap: 30, isFlipped: false).map(\.point.x) == [135, 150])
        let behind = try #require(map.namedStreet(near: MapPoint(x: 300, y: 100), within: 50))
        #expect(behind.letters(widths: [10, 20], gap: 30, isFlipped: false).map(\.point.x) == [245, 260])
    }

    @Test func aFlippedNameTakesTheSamePlaceButReadsBackward() throws {
        let street = try #require(squares([(1, [(0, 100), (400, 100)])]).namedStreet(near: MapPoint(x: 100, y: 100), within: 50))
        let letters = street.letters(widths: [10, 20], gap: 30, isFlipped: true)
        #expect(letters.map(\.point.x) == [155, 140])
        #expect(letters.map(\.heading) == [-90, -90])
    }

    @Test func lettersFollowABendAndGoOnPastTheEnd() throws {
        let street = try #require(squares([(1, [(0, 0), (100, 0), (100, 50)])]).namedStreet(near: MapPoint(x: 0, y: 0), within: 50))
        let letters = street.letters(widths: [20, 40, 40, 40], gap: 50, isFlipped: false)
        #expect(letters.map { $0.heading.rounded() } == [90, 72, 0, 0])
        #expect(letters.last?.point == MapPoint(x: 100, y: 70))
    }

    @Test func aNameIsNeverUpsideDownAndDoesNotFlicker() {
        #expect(!readsBackward(turn: 90, was: true))
        #expect(readsBackward(turn: 270, was: false))
        #expect(!readsBackward(turn: 30, was: true) && !readsBackward(turn: 390, was: true))
        for turn in [-5.0, 0, 5, 175, 180, 185] {
            #expect(readsBackward(turn: turn, was: true) && !readsBackward(turn: turn, was: false))
        }
    }
}
