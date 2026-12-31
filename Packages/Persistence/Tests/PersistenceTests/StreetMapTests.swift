import Foundation
import GRDB
import RideCore
import Testing
@testable import Persistence

struct StreetMapTests {
    /// Laid out the way `tools/make_map.py` does it, with one street in square 1001.
    @Test func onlyTheSquaresAroundYouAreRead() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try DatabaseQueue(path: url.path)
        try file.write { db in
            try db.execute(sql: """
                CREATE TABLE map (south REAL, west REAL, x_per_degree REAL, y_per_degree REAL);
                CREATE TABLE square (id INTEGER PRIMARY KEY, lines BLOB NOT NULL, signs BLOB NOT NULL);
                INSERT INTO map VALUES (10, 20, 100000, 111320);
                INSERT INTO square VALUES (1001, x'010200' || x'0400080020000C00', x'01FF10001400');
                """)
        }
        try file.close()

        let map = try StreetMap(url: url)
        let here = map.grid.point(Place(latitude: 10 + 750 / 111_320.0, longitude: 20.0075))
        #expect(abs(here.x - 750) < 0.01 && abs(here.y - 750) < 0.01)

        let square = try #require(try map.squares(within: 150, of: here).first)
        #expect(square.lines.first?.points == [MapPoint(x: 501, y: 502), MapPoint(x: 508, y: 503)])
        #expect(square.signs.first?.point == MapPoint(x: 504, y: 505))
        // A route through the square finds it once.
        let route = [here, MapPoint(x: 760, y: 750), MapPoint(x: 5250, y: 5250)]
        #expect(try map.squares(within: 150, of: route).flatMap(\.lines).count == 1)
        // Outside the map there is nothing to draw.
        #expect(try map.squares(within: 10, of: MapPoint(x: 5250, y: 5250)).flatMap(\.lines).isEmpty)
    }

    @Test func noMapIsAnError() {
        #expect(throws: (any Error).self) {
            try StreetMap(url: FileManager.default.temporaryDirectory.appending(path: "none.sqlite"))
        }
    }
}
