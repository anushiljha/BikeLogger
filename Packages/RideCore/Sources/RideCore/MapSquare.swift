import Foundation

/// Meters east and north of the map's southwest corner.
public struct MapPoint: Hashable, Sendable {
    public let x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Turns degrees into the map's meters. `tools/make_map.py` says how the map is laid out.
public struct MapGrid: Equatable, Sendable {
    static let squareSize = 500.0

    let south, west, xPerDegree, yPerDegree: Double

    public init(south: Double, west: Double, xPerDegree: Double, yPerDegree: Double) {
        self.south = south
        self.west = west
        self.xPerDegree = xPerDegree
        self.yPerDegree = yPerDegree
    }

    /// For when there is no map.
    public init(around place: Place) {
        let perDegree = 111_320.0
        self.init(
            south: place.latitude, west: place.longitude,
            xPerDegree: perDegree * cos(place.latitude * .pi / 180), yPerDegree: perDegree
        )
    }

    public func point(_ place: Place) -> MapPoint {
        MapPoint(x: (place.longitude - west) * xPerDegree, y: (place.latitude - south) * yPerDegree)
    }

    public func place(_ point: MapPoint) -> Place {
        Place(latitude: south + point.y / yPerDegree, longitude: west + point.x / xPerDegree)
    }

    /// The squares that hold anything within `meters` of `point`.
    public static func squares(within meters: Double, of point: MapPoint) -> [Int] {
        func indexes(_ value: Double) -> ClosedRange<Int> {
            Int(((value - meters) / squareSize).rounded(.down))...Int(((value + meters) / squareSize).rounded(.down))
        }
        return indexes(point.y).flatMap { row in
            indexes(point.x).filter { (0..<1000).contains($0) && row >= 0 }.map { 1000 * row + $0 }
        }
    }
}

/// One square of the map file.
public struct MapSquare: Sendable {
    public struct Line: Equatable, Sendable {
        /// False for a path or a service road, which is drawn narrower.
        public let isStreet: Bool
        /// Which of the map's names it has.
        public let name: Int?
        public let points: [MapPoint]
    }

    public struct Sign: Equatable, Sendable {
        public enum Kind: UInt8, Sendable {
            case stop, light, crossing
        }

        public let kind: Kind
        /// In degrees clockwise from north. For a stop sign it's the way you ride when the
        /// sign is for you, and for a crossing the way the road runs.
        public let heading: Double?
        public let point: MapPoint

        /// How far it's turned from the way you ride, from -180 to 180 degrees. One that
        /// doesn't say which way it faces counts as straight ahead.
        func angle(from yours: Double) -> Double {
            heading.map { ($0 - yours).remainder(dividingBy: 360) } ?? 0
        }

        /// One that faces another road isn't for you.
        func isForYou(heading yours: Double) -> Bool { abs(angle(from: yours)) <= 60 }
    }

    public private(set) var lines: [Line] = []
    public private(set) var signs: [Sign] = []
    /// Outlines, without their first point again at the end. A building at the edge of a square is
    /// whole in both squares. Water and parks are cut there, and an island is an outline that runs
    /// the other way around.
    public let buildings, water, parks: [[MapPoint]]

    /// Stops at anything that doesn't fit, since a broken map mustn't end a ride.
    public init(
        id: Int, lines lineBytes: [UInt8], names nameBytes: [UInt8] = [], signs signBytes: [UInt8],
        buildings: [UInt8] = [], water: [UInt8] = [], parks: [UInt8] = []
    ) {
        let west = Double(id % 1000) * MapGrid.squareSize, south = Double(id / 1000) * MapGrid.squareSize
        func number(_ bytes: [UInt8], at index: Int) -> Int {
            Int(bytes[index]) + 256 * Int(bytes[index + 1])
        }
        // Below zero for the part of a building that is outside the square.
        func meters(_ bytes: [UInt8], at index: Int) -> Double {
            Double(Int16(truncatingIfNeeded: number(bytes, at: index))) / 4
        }
        func point(_ bytes: [UInt8], at index: Int) -> MapPoint {
            MapPoint(x: west + meters(bytes, at: index), y: south + meters(bytes, at: index + 2))
        }
        func outlines(_ bytes: [UInt8]) -> [[MapPoint]] {
            var outlines: [[MapPoint]] = [], next = 0
            while next + 2 <= bytes.count {
                let first = next + 2, end = first + 4 * number(bytes, at: next)
                guard end <= bytes.count else { break }
                outlines.append(stride(from: first, to: end, by: 4).map { point(bytes, at: $0) })
                next = end
            }
            return outlines
        }
        self.buildings = outlines(buildings)
        self.water = outlines(water)
        self.parks = outlines(parks)

        var next = 0
        while next + 3 <= lineBytes.count {
            let first = next + 3, end = first + 4 * number(lineBytes, at: next + 1)
            guard end <= lineBytes.count else { break }
            let nameIndex = 2 * lines.count
            let name = nameIndex + 2 <= nameBytes.count ? number(nameBytes, at: nameIndex) : 0
            lines.append(Line(
                isStreet: lineBytes[next] == 1,
                name: name == 0 ? nil : name,
                points: stride(from: first, to: end, by: 4).map { point(lineBytes, at: $0) }
            ))
            next = end
        }
        for index in stride(from: 0, to: signBytes.count - 5, by: 6) {
            guard let kind = Sign.Kind(rawValue: signBytes[index]) else { break }
            let heading = signBytes[index + 1]
            signs.append(Sign(
                kind: kind, heading: heading == 255 ? nil : Double(heading) * 2, point: point(signBytes, at: index + 2)
            ))
        }
    }
}
