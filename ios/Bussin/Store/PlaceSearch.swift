import Foundation
import MapKit
import Observation

/// One row on the search screen: an NYU building Bussin knows by name, or an Apple Maps suggestion.
enum SearchResult: Hashable {
    case nyu(Destination)
    case apple(MKLocalSearchCompletion)

    var title: String {
        switch self {
        case .nyu(let d): d.name
        case .apple(let c): c.title
        }
    }
    var subtitle: String {
        switch self {
        case .nyu(let d): d.subtitle
        case .apple(let c): c.subtitle
        }
    }
}

/// Type-ahead suggestions: NYU buildings first, then Apple Maps, kept to where the shuttles run.
@Observable @MainActor
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var suggestions: [MKLocalSearchCompletion] = []
    private(set) var nyuMatches: [Destination] = []
    private(set) var failed = false
    /// True from a keystroke until Apple answers it, so an empty list doesn't flash "no matches".
    private(set) var waiting = false
    var query = "" {
        didSet {
            let q = query.trimmingCharacters(in: .whitespaces)
            nyuMatches = NYUPlaces.matches(q).map(\.destination)
            if q.isEmpty { suggestions = []; failed = false; waiting = false }
            else { waiting = true; completer.queryFragment = q }
        }
    }

    /// What the list shows, in order: NYU buildings, then Apple's suggestions that aren't the same place.
    var results: [SearchResult] {
        let nyuNames = Set(nyuMatches.map { $0.name.lowercased() })
        return nyuMatches.map(SearchResult.nyu)
            + suggestions.filter { !nyuNames.contains($0.title.lowercased()) }.map(SearchResult.apple)
    }

    /// Washington Square to MetroTech to Langone, with room around it.
    static let serviceArea = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.722, longitude: -73.985),
        span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.10))

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.serviceArea
        // Only places inside the area. Without this, a typo can put a village in India at the top.
        completer.regionPriority = .required
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// Turn a tapped row into a place with a coordinate.
    func resolve(_ result: SearchResult) async -> Destination? {
        switch result {
        case .nyu(let d):
            return d
        case .apple(let completion):
            let request = MKLocalSearch.Request(completion: completion)
            request.region = Self.serviceArea
            request.regionPriority = .required
            guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
            let c = item.placemark.coordinate
            return Destination(name: item.name ?? completion.title, subtitle: completion.subtitle,
                               latitude: c.latitude, longitude: c.longitude)
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.suggestions = results; self.failed = false; self.waiting = false }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        // Apple reports "nothing found" as an error too. Only a network problem is a failure.
        let offline = (error as NSError).domain == NSURLErrorDomain
            || (error as? MKError)?.code == .serverFailure || (error as? MKError)?.code == .loadingThrottled
        Task { @MainActor in self.suggestions = []; self.failed = offline; self.waiting = false }
    }
}
