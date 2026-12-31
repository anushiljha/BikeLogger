import MapKit
import RideCore
import SwiftUI

/// The magnifier in Home's corner. It opens into the search field, with what it finds under it. With a place
/// chosen it's an ✕ that clears it.
struct HomeSearch: View {
    static let size = 48.0

    let home: HomeModel
    let go: (Destination) -> Void
    @State private var search = PlaceSearch()
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                if home.isSearching { field.transition(.opacity) }
                corner
            }
            if home.isSearching { rows.transition(.opacity) }
        }
        .frame(maxWidth: home.isSearching ? .infinity : Self.size)
        .background(Color(.card), in: .rect(cornerRadius: Self.size / 2))
        .clipShape(.rect(cornerRadius: Self.size / 2))
        .onChange(of: home.isSearching) {
            isTyping = home.isSearching
            search.text = ""
            search.lookAround(home.here)
        }
    }

    private var field: some View {
        TextField("Where to?", text: $search.text, prompt: Text("Where to?").foregroundStyle(Color(.inkSoft)))
            .font(.strong)
            .foregroundStyle(Color(.ink))
            .tint(Color(.wayThere))
            .focused($isTyping)
            .submitLabel(.go)
            .autocorrectionDisabled()
            .onSubmit(goToFirst)
            .padding(.leading, 20)
    }

    private var corner: some View {
        let isClear = home.isSearching || home.target != nil
        return Button {
            withAnimation(.settle(0.46)) { if isClear { home.choose(nil) } else { home.search(true) } }
        } label: {
            Image(systemName: isClear ? "xmark" : "magnifyingglass")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color(.ink))
                .contentTransition(.opacity)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isClear ? "Clear" : "Search")
    }

    // MARK: What it finds

    /// Yours come first. Without anything typed, it's all of them.
    private var kept: [KeptPlace] {
        search.text.isEmpty ? home.offered : home.offered.filter { $0.matches(search.text) }
    }

    /// As many as fit above the keyboard.
    private var found: ArraySlice<MKLocalSearchCompletion> { search.found.prefix(5 - kept.count) }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(kept) { place in
                Button { choose(place) } label: { row(for: place) }
            }
            ForEach(found, id: \.self) { words in
                Button { choose(words) } label: { row(for: words) }
            }
            if let problem = search.problem {
                Text(problem).font(.reading).foregroundStyle(Color(.warn)).padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .padding(.bottom, kept.isEmpty && found.isEmpty && search.problem == nil ? 0 : 8)
    }

    private func row(for place: KeptPlace) -> some View {
        HStack(spacing: 13) {
            if let here = home.here {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .rotationEffect(.degrees(bearing(from: here, to: place.place) - (home.heading ?? 0)))
                    .frame(width: 22)
            }
            Text(place.name).font(.strong)
            Spacer(minLength: 0)
            if let here = home.here {
                Text("\(milesText(distance(from: here, to: place.place))) mi")
                    .font(.reading).foregroundStyle(Color(.inkSoft)).monospacedDigit()
            }
        }
        .foregroundStyle(Color(.ink))
        .padding(.horizontal, 20)
        .frame(minHeight: 48)
        .contentShape(.rect)
    }

    private func row(for words: MKLocalSearchCompletion) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(words.title).font(.strong).foregroundStyle(Color(.ink))
            if !words.subtitle.isEmpty {
                Text(words.subtitle).font(.reading).foregroundStyle(Color(.inkSoft))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    private func choose(_ place: KeptPlace) {
        withAnimation(.settle(0.46)) { home.choose(place.target) }
    }

    /// Apple allows its places only on its own map, so this one isn't drawn on Home's.
    private func choose(_ words: MKLocalSearchCompletion) {
        withAnimation(.settle(0.46)) { home.search(false) }
        go(.found(words))
    }

    private func goToFirst() {
        if let place = kept.first { choose(place) } else if let words = found.first { choose(words) }
    }
}

/// Apple's suggestions for what you've typed so far.
@Observable
private final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var found: [MKLocalSearchCompletion] = []
    private(set) var problem: String?
    var text = "" {
        didSet {
            problem = nil
            if text.isEmpty { found = [] }
            completer.queryFragment = text
        }
    }
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// Places you could ride to come first.
    func lookAround(_ here: Place?) {
        guard let here else { return }
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(here), latitudinalMeters: 30_000, longitudinalMeters: 30_000
        )
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard !text.isEmpty else { return }
        found = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        guard !text.isEmpty else { return }
        problem = "Couldn't search. \(error.localizedDescription)"
    }
}
