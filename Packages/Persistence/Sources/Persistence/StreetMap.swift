import Foundation
import GRDB
import RideCore

/// The map file, read a few squares at a time, so it takes almost no memory.
public final class StreetMap {
    /// How far away a street can be and still name the place you're at, since a ride can start in
    /// the middle of a large parking lot.
    static let nameReach = 200.0

    public let grid: MapGrid
    private let file: DatabaseQueue
    /// The squares around you, so the file is only read when you reach a new one.
    private var loaded: [Int: MapSquare] = [:]

    public init(url: URL) throws {
        var settings = Configuration()
        settings.readonly = true
        file = try DatabaseQueue(path: url.path, configuration: settings)
        grid = try file.read { db in
            let map = try Row.fetchOne(db, sql: "SELECT * FROM map")!
            return MapGrid(
                south: map["south"], west: map["west"],
                xPerDegree: map["x_per_degree"], yPerDegree: map["y_per_degree"]
            )
        }
    }

    /// The squares with anything within `meters` of `point`. One with nothing to draw is empty.
    public func squares(within meters: Double, of point: MapPoint) throws -> [MapSquare] {
        try squares(MapGrid.squares(within: meters, of: point))
    }

    /// The same for a whole route.
    public func squares(within meters: Double, of route: [MapPoint]) throws -> [MapSquare] {
        try squares(Array(Set(route.flatMap { MapGrid.squares(within: meters, of: $0) })))
    }

    /// The name of the street or path you're on, or of the nearest one. Nil if none is near, or
    /// if the map is from before the names.
    public func streetName(near here: MapPoint) throws -> String? {
        let line = try squares(within: Self.nameReach, of: here).namedLine(near: here, within: Self.nameReach)
        guard let id = line?.name else { return nil }
        return try file.read { db in
            try String.fetchOne(db, sql: "SELECT name FROM street_name WHERE id = ?", arguments: [id])
        }
    }

    private func squares(_ ids: [Int]) throws -> [MapSquare] {
        loaded = loaded.filter { ids.contains($0.key) }
        for id in ids where loaded[id] == nil {
            let row = try file.read { db in
                try Row.fetchOne(db, sql: "SELECT * FROM square WHERE id = ?", arguments: [id])
            }
            // Empty for a square without anything, and for a column that an older map doesn't have.
            func bytes(_ column: String) -> [UInt8] {
                (row?[column] as Data?).map { [UInt8]($0) } ?? []
            }
            loaded[id] = MapSquare(
                id: id, lines: bytes("lines"), names: bytes("names"), signs: bytes("signs"),
                buildings: bytes("buildings"), water: bytes("water"), parks: bytes("parks")
            )
        }
        return ids.compactMap { loaded[$0] }
    }
}
