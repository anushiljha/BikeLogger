import MapKit
import RideCore
import SwiftUI

/// Type a place and pick it. Only for a ride with directions; Start ride on Home needs none.
struct WhereToView: View {
    let recorder: RideRecorder
    let guide: RideGuide
    @State private var search = PlaceSearch()

    var body: some View {
        NavigationStack {
            List {
                if let problem = search.problem {
                    Text(problem).font(.reading).foregroundStyle(Color(.warn)).listRowBackground(Color.clear)
                }
                ForEach(search.found, id: \.self) { found in
                    NavigationLink {
                        RoutesView(found: found, recorder: recorder, guide: guide)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(found.title).font(.strong).foregroundStyle(Color(.ink))
                            if !found.subtitle.isEmpty {
                                Text(found.subtitle).font(.reading).foregroundStyle(Color(.inkSoft))
                            }
                        }
                    }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .listRowBackground(Color.clear)
                }
                .listSectionSeparator(.hidden, edges: .top)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(.page))
            .navigationTitle("Where to?")
            .searchable(text: $search.text, prompt: "A place or an address")
            .searchPresentationToolbarBehavior(.avoidHidingContent)
        }
        .onAppear { search.lookAround(recorder.lastKnownPlace) }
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
    func lookAround(_ here: CLLocationCoordinate2D?) {
        guard let here else { return }
        completer.region = MKCoordinateRegion(center: here, latitudinalMeters: 30_000, longitudinalMeters: 30_000)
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
