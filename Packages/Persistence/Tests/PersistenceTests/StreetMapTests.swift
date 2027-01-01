import Foundation
import GRDB
import RideCore
import Testing
@testable import Persistence

struct StreetMapTests {
    private let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")

    /// Laid out the way `tools/make_map.py` does it, with one street in square 1001.
    private func makeMap(columns: String = "", values: String = "", also: String = "") throws -> StreetMap {
        let file = try DatabaseQueue(path: url.path)
        try file.write { db in
            try db.execute(sql: """
                CREATE TABLE map (south REAL, west REAL, x_per_degree REAL, y_per_degree REAL);
                CREATE TABLE square (id INTEGER PRIMARY KEY, lines BLOB NOT NULL, signs BLOB NOT NULL\(columns));
                INSERT INTO map VALUES (10, 20, 100000, 111320);
                INSERT INTO square VALUES (1001, x'010200' || x'0400080020000C00', x'01FF10001400'\(values));
                \(also)
                """)
        }
        try file.close()
        return try StreetMap(url: url)
    }

    @Test func onlyTheSquaresAroundYouAreRead() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let map = try makeMap()
        let here = map.grid.point(Place(latitude: 10 + 750 / 111_320.0, longitude: 20.0075))
        #expect(abs(here.x - 750) < 0.01 && abs(here.y - 750) < 0.01)

        let square = try #require(try map.squares(within: 150, of: here).first)
        #expect(square.lines.first?.points == [MapPoint(x: 501, y: 502), MapPoint(x: 508, y: 503)])
        #expect(square.signs.first?.point == MapPoint(x: 504, y: 505))
        // This map is from before the buildings, the water, the parks and the names.
        #expect(square.buildings.isEmpty && square.water.isEmpty && square.parks.isEmpty)
        #expect(try map.streetName(near: MapPoint(x: 508, y: 503)) == nil)
        // A route through the square finds it once.
        let route = [here, MapPoint(x: 760, y: 750), MapPoint(x: 5250, y: 5250)]
        #expect(try map.squares(within: 150, of: route).flatMap(\.lines).count == 1)
        // Outside the map there is nothing to draw.
        #expect(try map.squares(within: 10, of: MapPoint(x: 5250, y: 5250)).flatMap(\.lines).isEmpty)
    }

    /// Why the app never replaces the map during a ride. SQLite takes a moment to notice.
    @Test func aMapThatWasReplacedHasToBeOpenedAgain() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        func streets(in map: StreetMap) throws -> Int {
            try map.area(within: 150, of: MapPoint(x: 750, y: 750), hasBuildings: true).flatMap(\.lines).count
        }
        let map = try makeMap()
        #expect(try streets(in: map) == 1)
        try Data(contentsOf: url).write(to: url, options: .atomic)
        for _ in 0..<100 where (try? streets(in: map)) != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(throws: (any Error).self) { try streets(in: map) }
        #expect(try streets(in: StreetMap(url: url)) == 1)
    }

    @Test func outlinesAreReadIfTheMapHasThem() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        // Three corners, the last one 2 m west of the square.
        let map = try makeMap(
            columns: ", buildings BLOB NOT NULL, water BLOB NOT NULL, parks BLOB NOT NULL",
            values: ", x'03000400080020000C00F8FF1000', x'010004000800', x''"
        )
        let square = try #require(try map.squares(within: 150, of: MapPoint(x: 750, y: 750)).first)
        #expect(square.buildings == [[MapPoint(x: 501, y: 502), MapPoint(x: 508, y: 503), MapPoint(x: 498, y: 504)]])
        #expect(square.water == [[MapPoint(x: 501, y: 502)]])
        #expect(square.parks.isEmpty)

        // A picture of a large area has them too, but from far away it's quicker without the buildings.
        let area = try map.area(within: 600, of: MapPoint(x: 750, y: 750), hasBuildings: false)
        #expect(area.count == 9)
        #expect(area.flatMap(\.lines).count == 1 && area.flatMap(\.water).count == 1 && area.allSatisfy(\.buildings.isEmpty))
        #expect(try map.area(within: 100, of: MapPoint(x: 750, y: 750), hasBuildings: true).first?.buildings.count == 1)
    }

    @Test func theNearestStreetHasItsName() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let map = try makeMap(columns: ", names BLOB NOT NULL", values: ", x'0201'", also: """
            CREATE TABLE street_name (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
            INSERT INTO street_name VALUES (1, 'Elm Street'), (258, 'Oak Street');
            """)
        #expect(try map.streetName(near: MapPoint(x: 508, y: 600)) == "Oak Street")
        // In the next square, but still near.
        #expect(try map.streetName(near: MapPoint(x: 400, y: 503)) == "Oak Street")
        #expect(try map.streetName(near: MapPoint(x: 508, y: 750)) == nil)

        // With its line, for writing the name along it.
        let street = try #require(try map.street(near: MapPoint(x: 501, y: 520)))
        #expect(street.name == "Oak Street")
        let letter = street.street.letters(widths: [1], gap: 2, isFlipped: false).first
        #expect(letter.map { $0.point.x > 501 && $0.point.x < 508 } == true)
        #expect(try map.street(near: MapPoint(x: 508, y: 750)) == nil)
    }

    @Test func noMapIsAnError() {
        #expect(throws: (any Error).self) {
            try StreetMap(url: FileManager.default.temporaryDirectory.appending(path: "none.sqlite"))
        }
    }
}
