import Foundation

/// A place you keep, to ride there from anywhere: Home, and up to three more.
public struct KeptPlace: Codable, Hashable, Identifiable, Sendable {
    /// You're already at a place this close: a tenth of a mile.
    static let near = 161.0

    public let id: UUID
    public var name: String
    public var latitude, longitude: Double

    public init(id: UUID = UUID(), name: String, at place: Place) {
        self.id = id
        self.name = name
        latitude = place.latitude
        longitude = place.longitude
    }

    public var place: Place { Place(latitude: latitude, longitude: longitude) }

    /// Nobody needs the way to where they are.
    public func isAway(from here: Place) -> Bool { distance(from: here, to: place) > Self.near }

    /// Whether one of its words starts with what you've typed.
    public func matches(_ typed: String) -> Bool {
        let typed = typed.trimmingCharacters(in: .whitespaces).lowercased(), name = name.lowercased()
        return name.hasPrefix(typed) || name.split(separator: " ").contains { $0.hasPrefix(typed) }
    }
}

/// In degrees clockwise from north.
public func bearing(from a: Place, to b: Place) -> Double {
    let there = MapGrid(around: a).point(b)
    return atan2(there.x, there.y) * 180 / .pi
}
