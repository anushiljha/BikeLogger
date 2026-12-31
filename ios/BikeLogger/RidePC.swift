import Foundation

/// Your PC, where `tools/receive_rides.py` waits for rides. It takes these four requests
/// and no other, so nothing the app does can remove or replace a ride there.
nonisolated struct RidePC: Sendable {
    /// Ends in a slash, and names are added after it.
    let address: URL

    /// Why a request came to nothing.
    nonisolated enum Problem: Error {
        case noAnswer, turnedAway, noRoom, notSaved, namesNotSaved, wrongAddress, noMap

        var sentence: String {
            switch self {
            case .noAnswer: "Your PC didn't answer, so new rides are only on this phone. Check that it's on and Tailscale is connected."
            case .turnedAway: "Your PC turned the ride away. It only takes rides from your Tailscale login."
            case .noRoom: "Your PC is out of room."
            case .notSaved: "The ride didn't save on your PC."
            case .namesNotSaved: "The names of your rides didn't save on your PC. Check that it runs the newest receive_rides.py."
            case .wrongAddress: "There's no place for rides at that address. It usually ends in /rides/."
            case .noMap: "The new map didn't arrive. The app tries again the next time you open it."
            }
        }
    }

    /// What the PC has: the names of its rides, the fingerprint of its map, if there is one, and
    /// how many bytes the rides take, which an older `receive_rides.py` doesn't say.
    nonisolated struct Listing: Decodable {
        let rides: [String]
        let map: String?
        let size: Int?
    }

    nonisolated private struct Saved: Decodable { let sha256: String }

    nonisolated private struct SavedNames: Decodable { let names: [String: String] }

    /// Reads the address as typed or pasted. Nil unless it's a plain `https` one.
    init?(typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: text.contains("://") ? text : "https://\(text)"),
              parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false, parts.user == nil
        else { return nil }
        if !parts.path.hasSuffix("/") { parts.path += "/" }
        guard let url = parts.url else { return nil }
        address = url
    }

    @concurrent
    func listing() async throws(Problem) -> Listing {
        let session = Self.session()
        defer { session.invalidateAndCancel() }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(from: address, delegate: SameHostOnly())
        } catch {
            throw .noAnswer
        }
        switch Self.status(of: response) {
        case 200: break
        case 403: throw .turnedAway
        // Tailscale answers for a PC whose receiver isn't running.
        case 502: throw .noAnswer
        default: throw .wrongAddress
        }
        guard let listing = try? JSONDecoder().decode(Listing.self, from: data) else { throw .wrongAddress }
        return listing
    }

    /// The map with this fingerprint. Anything else, such as half of it, doesn't count.
    @concurrent
    func map(_ fingerprint: String) async throws(Problem) -> Data {
        let session = Self.session()
        defer { session.invalidateAndCancel() }
        guard let (data, response) = try? await session.data(from: address.appending(path: "map"), delegate: SameHostOnly()),
              Self.status(of: response) == 200, sha256(data) == fingerprint
        else { throw .noMap }
        return data
    }

    /// Sends one ride. It counts only once the PC has saved it and read back the same bytes.
    @concurrent
    func send(_ file: URL, as name: String) async throws(Problem) {
        var request = URLRequest(url: address.appending(path: name))
        request.httpMethod = "PUT"

        let session = Self.session()
        defer { session.invalidateAndCancel() }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.upload(for: request, fromFile: file, delegate: SameHostOnly())
        } catch {
            throw .noAnswer
        }
        switch Self.status(of: response) {
        case 200, 201: break
        case 403: throw .turnedAway
        case 502: throw .noAnswer
        case 507: throw .noRoom
        default: throw .notSaved
        }
        guard let saved = try? JSONDecoder().decode(Saved.self, from: data),
              let sent = try? Data(contentsOf: file, options: .alwaysMapped),
              saved.sha256 == sha256(sent)
        else { throw .notSaved }
    }

    /// Sends what you call your rides, by their files. The PC keeps the names of any others.
    @concurrent
    func send(_ names: [String: String]) async throws(Problem) {
        var request = URLRequest(url: address.appending(path: "names"))
        request.httpMethod = "PUT"

        let session = Self.session()
        defer { session.invalidateAndCancel() }
        guard let body = try? JSONEncoder().encode(names) else { throw .namesNotSaved }
        guard let (data, response) = try? await session.upload(for: request, from: body, delegate: SameHostOnly()) else {
            throw .noAnswer
        }
        guard Self.status(of: response) == 200, let saved = try? JSONDecoder().decode(SavedNames.self, from: data),
              names.allSatisfy({ saved.names[$0.key] == $0.value })
        else { throw .namesNotSaved }
    }

    /// Gives up after 30 seconds without progress, or 10 minutes in all: an hour of riding
    /// is about 40 MB, which takes a while over a phone network. Nothing is kept on disk.
    private static func session() -> URLSession {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 30
        settings.timeoutIntervalForResource = 600
        return URLSession(configuration: settings)
    }

    private static func status(of response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}

/// Follows a redirect only within the same host, over `https`, so a ride can't be sent
/// anywhere else.
nonisolated private final class SameHostOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let isSameHost = request.url?.scheme == "https" && request.url?.host() == task.originalRequest?.url?.host()
        completionHandler(isSameHost ? request : nil)
    }
}
