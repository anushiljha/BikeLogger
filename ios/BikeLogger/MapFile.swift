import CryptoKit
import Foundation

/// The streets and signs around you, in one small file. Your PC makes it with
/// `tools/make_map.py`, which also says how it's laid out.
nonisolated enum MapFile {
    static let url = URL.applicationSupportDirectory.appending(path: "Map.sqlite")

    /// Changes whenever the file does. Nil until there is one.
    @concurrent
    static func fingerprint() async -> String? {
        (try? Data(contentsOf: url)).map(sha256)
    }

    /// Takes the old map's place only once all of this one is written. Anything that has the old one
    /// open can't read it anymore, so never do this during a ride. It doesn't leave the main thread, so
    /// no ride can start halfway.
    static func replace(with map: Data) throws {
        try map.write(to: url, options: .atomic)
    }
}

nonisolated func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
