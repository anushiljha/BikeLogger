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
        return try line?.name.flatMap(name)
    }

    /// That street, with its line, to write its name along it.
    public func street(near here: MapPoint) throws -> (name: String, street: NamedStreet)? {
        // A name is longer than the way to its street.
        let street = try squares(within: 3 * Self.nameReach, of: here).namedStreet(near: here, within: Self.nameReach)
        guard let street, let name = try name(street.name) else { return nil }
        return (name, street)
    }

    /// A large area at once, for a picture of it, so it isn't kept. Buildings are most of the work, and from far
    /// away they aren't drawn.
    public func area(within meters: Double, of point: MapPoint, hasBuildings: Bool) throws -> [MapSquare] {
        try file.read { db in
            try MapGrid.squares(within: meters, of: point).map { try Self.square($0, in: db, hasBuildings: hasBuildings) }
        }
    }

    private func name(_ id: Int) throws -> String? {
        try file.read { db in
            try String.fetchOne(db, sql: "SELECT name FROM street_name WHERE id = ?", arguments: [id])
        }
    }

    private func squares(_ ids: [Int]) throws -> [MapSquare] {
        loaded = loaded.filter { ids.contains($0.key) }
        for id in ids where loaded[id] == nil {
            loaded[id] = try file.read { try Self.square(id, in: $0, hasBuildings: true) }
        }
        return ids.compactMap { loaded[$0] }
    }

    private static func square(_ id: Int, in db: Database, hasBuildings: Bool) throws -> MapSquare {
        let statement = try db.cachedStatement(sql: "SELECT * FROM square WHERE id = ?")
        let row = try Row.fetchOne(statement, arguments: [id])
        // Empty for a square without anything, and for a column that an older map doesn't have.
        func bytes(_ column: String) -> [UInt8] {
            (row?[column] as Data?).map { [UInt8]($0) } ?? []
        }
        return MapSquare(
            id: id, lines: bytes("lines"), names: bytes("names"), signs: bytes("signs"),
            buildings: hasBuildings ? bytes("buildings") : [], water: bytes("water"), parks: bytes("parks")
        )
    }
}
