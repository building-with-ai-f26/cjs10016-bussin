import SwiftUI
import MapKit

struct SearchView: View {
    let saved: SavedPlaces
    @Binding var path: [Place]
    /// Set when choosing a trip's starting point instead of a destination: the pick goes here,
    /// and nothing is added to recents.
    var onPick: ((Destination, Analytics.PlaceSource) -> Void)? = nil
    var title = "Where to?"
    @State private var search = PlaceSearch()
    @State private var resolving = false
    @State private var lookupFailed = false
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var search = search
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Address, building, or restaurant", text: $search.query)
                        .focused($focused)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if resolving { ProgressView() }
                }
            }
            if search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                savedSection("Favorites", saved.favorites, icon: "star.fill")
                savedSection("Recent", saved.recents.filter { !saved.isFavorite($0) }, icon: "clock")
            } else if let message = Self.emptyMessage(query: search.query, results: search.results.count,
                                                      failed: search.failed || lookupFailed, waiting: search.waiting) {
                Text(message).foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(search.results, id: \.self) { s in
                        Button { Task { await pick(s) } } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.title).foregroundStyle(Color.primary)
                                if !s.subtitle.isEmpty {
                                    Text(s.subtitle).font(.footnote).foregroundStyle(Color.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            focused = true
            Analytics.capture("search_opened")
        }
    }

    /// What the list says instead of suggestions, if anything. Never a blank list: when nothing
    /// matches, say so and say what to try.
    static func emptyMessage(query: String, results: Int, failed: Bool, waiting: Bool) -> String? {
        if failed { return "Search isn't reachable right now. Check your connection and try again." }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard results == 0, !waiting, !q.isEmpty else { return nil }
        return "Nothing near NYU's shuttles matches “\(q)”. Try a building like Palladium or Tandon, a street address, or a place name."
    }

    @ViewBuilder
    private func savedSection(_ title: String, _ places: [Destination], icon: String) -> some View {
        if !places.isEmpty {
            Section(title) {
                ForEach(places) { d in
                    Button { open(d, from: title == "Favorites" ? .favorite : .recent) } label: { Label(d.name, systemImage: icon).foregroundStyle(Color.primary) }
                }
            }
        }
    }

    private func pick(_ s: SearchResult) async {
        resolving = true
        defer { resolving = false }
        guard let d = await search.resolve(s) else { lookupFailed = true; return }
        lookupFailed = false
        if case .nyu = s { Analytics.capture("nyu_place_picked") }   // no name, like every event
        open(d, from: .search)
    }

    /// Replace the search screen with the answer, so Back goes home.
    private func open(_ d: Destination, from source: Analytics.PlaceSource) {
        if let onPick { onPick(d, source); return }
        Analytics.capture("place_selected", ["source": source.rawValue])
        saved.noteSearched(d)
        path = [.trip(d)]
    }
}
