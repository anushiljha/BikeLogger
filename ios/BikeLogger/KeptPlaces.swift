import Foundation
import Observation
import RideCore

/// Home, and up to three more places. They stay on this phone: they aren't in the rides, so they
/// don't go to your PC either.
@Observable
final class KeptPlaces {
    static let mostOthers = 3
    private static let key = "keptPlaces"

    var home: KeptPlace? { didSet { save() } }
    var others: [KeptPlace] { didSet { save() } }
    var all: [KeptPlace] { [home].compactMap(\.self) + others }

    private struct Saved: Codable {
        let home: KeptPlace?
        let others: [KeptPlace]
    }

    init() {
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        home = saved?.home
        others = saved?.others ?? []
    }

    /// The ones worth riding to. You're already at the others.
    func away(from here: Place?) -> [KeptPlace] {
        guard let here else { return [] }
        return all.filter { $0.isAway(from: here) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(Saved(home: home, others: others)), forKey: Self.key)
    }
}
