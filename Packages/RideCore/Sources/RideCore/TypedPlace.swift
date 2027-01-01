import Foundation

/// Something on the map that was searched for.
public struct FoundPlace: Hashable, Sendable {
    public enum Kind: Int, Sendable {
        case place, address, street
    }

    public let kind: Kind
    public let name: String
    /// A place's address, or an address's town. Empty if the map doesn't know it.
    public let detail: String
    /// For a street, the part of it nearest to you.
    public let point: MapPoint

    public init(kind: Kind, name: String, detail: String, point: MapPoint) {
        self.kind = kind
        self.name = name
        self.detail = detail
        self.point = point
    }
}

/// What you've typed to find a place, in plain lowercase words, the way `tools/make_map.py` writes the map's.
public struct TypedPlace: Equatable, Sendable {
    /// The map spells words out. Most short forms are how the word begins, like "ave" and "n", but not these.
    private static let long = [
        "blvd": "boulevard", "ct": "court", "ft": "fort", "hwy": "highway", "ln": "lane", "mt": "mount",
        "pkwy": "parkway", "rd": "road", "st": "saint",
    ]

    /// For each word, how the map's word can begin.
    public let beginnings: [[String]]

    public init(_ typed: String) {
        let plain = typed.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars.filter {
            $0.properties.generalCategory != .nonspacingMark && $0 != "'" && $0 != "\u{2019}"
        }
        let words = String(String.UnicodeScalarView(plain)).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        self.init(beginnings: words.map { [$0] + [Self.long[$0]].compactMap(\.self) })
    }

    private init(beginnings: [[String]]) {
        self.beginnings = beginnings
    }

    /// Without a number you mean the street, not every house on it.
    public var hasNumber: Bool { beginnings.contains { $0[0].first?.isNumber == true } }

    /// The map lacks most house numbers, so then its street is a start.
    public var withoutNumber: TypedPlace? {
        guard beginnings.count > 1, beginnings[0][0].allSatisfy(\.isNumber) else { return nil }
        return TypedPlace(beginnings: Array(beginnings.dropFirst()))
    }
}
