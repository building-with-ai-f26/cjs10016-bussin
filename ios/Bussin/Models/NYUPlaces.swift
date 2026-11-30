import Foundation

/// NYU buildings by the names students actually use. Apple Maps doesn't know "Palladium" means the
/// dorm, not the Times Square club, and a typo like "tandn" sends it to India, so these go first in
/// search. Coordinates came from Apple Maps for each street address on Nov 30, 2026.
enum NYUPlaces {
    struct Entry {
        let name: String
        let address: String
        let latitude: Double
        let longitude: Double
        /// Other names people type. The building name always counts too.
        let aliases: [String]

        var destination: Destination {
            Destination(name: name, subtitle: address, latitude: latitude, longitude: longitude)
        }
    }

    static let all: [Entry] = [
        Entry(name: "NYU Tandon School of Engineering", address: "6 MetroTech Center, Brooklyn",
              latitude: 40.69416, longitude: -73.98655, aliases: ["tandon", "poly", "nyu poly", "metrotech", "6 metrotech"]),
        Entry(name: "NYU Langone Health (Tisch Hospital)", address: "550 1st Ave",
              latitude: 40.74230, longitude: -73.97430, aliases: ["langone", "tisch hospital", "nyu hospital"]),
        Entry(name: "Palladium Hall", address: "140 E 14th St",
              latitude: 40.73345, longitude: -73.98813, aliases: ["palladium", "palladium gym", "palladium athletic facility"]),
        Entry(name: "Bobst Library", address: "70 Washington Square S",
              latitude: 40.72939, longitude: -73.99713, aliases: ["bobst", "library", "elmer holmes bobst"]),
        Entry(name: "Kimmel Center", address: "60 Washington Square S",
              latitude: 40.72990, longitude: -73.99789, aliases: ["kimmel"]),
        Entry(name: "Stern School of Business", address: "44 W 4th St",
              latitude: 40.72917, longitude: -73.99642, aliases: ["stern", "kmc", "tisch hall"]),
        Entry(name: "Gramercy Green", address: "316 3rd Ave",
              latitude: 40.73946, longitude: -73.98308, aliases: ["gramercy"]),
        Entry(name: "Lipton Hall", address: "33 Washington Square W",
              latitude: 40.73158, longitude: -73.99957, aliases: ["lipton"]),
        Entry(name: "Third Avenue North", address: "75 3rd Ave",
              latitude: 40.73140, longitude: -73.98819, aliases: ["third north", "3rd north", "3n"]),
        Entry(name: "Founders Hall", address: "120 E 12th St",
              latitude: 40.73211, longitude: -73.98926, aliases: ["founders"]),
        Entry(name: "Brittany Hall", address: "55 E 10th St",
              latitude: 40.73201, longitude: -73.99176, aliases: ["brittany"]),
        Entry(name: "Rubin Hall", address: "35 5th Ave",
              latitude: 40.73346, longitude: -73.99501, aliases: ["rubin"]),
        Entry(name: "Weinstein Hall", address: "5 University Pl",
              latitude: 40.73102, longitude: -73.99497, aliases: ["weinstein", "weinstein dining"]),
        Entry(name: "University Hall", address: "110 E 14th St",
              latitude: 40.73387, longitude: -73.98918, aliases: ["uhall", "u hall"]),
        Entry(name: "Coral Towers", address: "129 3rd Ave",
              latitude: 40.73343, longitude: -73.98672, aliases: ["coral"]),
        Entry(name: "Alumni Hall", address: "33 3rd Ave",
              latitude: 40.73023, longitude: -73.98904, aliases: ["alumni"]),
        Entry(name: "Carlyle Court", address: "25 Union Square W",
              latitude: 40.73630, longitude: -73.99111, aliases: ["carlyle"]),
        Entry(name: "Othmer Hall", address: "101 Johnson St, Brooklyn",
              latitude: 40.69513, longitude: -73.98633, aliases: ["othmer"]),
        Entry(name: "715 Broadway", address: "715 Broadway",
              latitude: 40.72951, longitude: -73.99388, aliases: ["715"]),
        Entry(name: "Silver Center", address: "100 Washington Square E",
              latitude: 40.73037, longitude: -73.99561, aliases: ["silver", "main building"]),
        Entry(name: "Courant Institute", address: "251 Mercer St",
              latitude: 40.72857, longitude: -73.99545, aliases: ["courant", "warren weaver"]),
        Entry(name: "Tisch School of the Arts", address: "721 Broadway",
              latitude: 40.72951, longitude: -73.99381, aliases: ["tisch", "tsoa", "721"]),
        Entry(name: "Twenty-Sixth Street Residence", address: "334 E 26th St",
              latitude: 40.73889, longitude: -73.97799, aliases: ["26th street", "26th"]),
        Entry(name: "Broome Street Residence", address: "400 Broome St",
              latitude: 40.72086, longitude: -73.99736, aliases: ["broome"]),
    ]

    /// Buildings whose name or nickname matches what's typed, best first, at most `limit`.
    /// Each typed word has to match the start of a word in the name (so "pall" finds Palladium),
    /// or be one letter off a word of five letters or more (so "tandn" finds Tandon).
    static func matches(_ query: String, limit: Int = 3) -> [Entry] {
        let typed = words(query)
        guard !typed.isEmpty, typed.joined().count >= 3 else { return [] }
        var scored: [(score: Int, entry: Entry)] = []
        for entry in all {
            let best = ([entry.name] + entry.aliases).map { score(typed, against: words($0)) }.max() ?? 0
            if best > 0 { scored.append((best, entry)) }
        }
        return scored.sorted { $0.score > $1.score }.prefix(limit).map(\.entry)
    }

    /// 3 per word that starts a name word, 2 per word one letter off, 0 if any typed word fails.
    private static func score(_ typed: [String], against name: [String]) -> Int {
        var total = 0
        for t in typed {
            if name.contains(where: { $0.hasPrefix(t) }) { total += 3 }
            else if t.count >= 4, name.contains(where: { $0.count >= 5 && oneEditApart(t, $0) }) { total += 2 }
            else { return 0 }
        }
        return total
    }

    static func words(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// True when one letter added, dropped, or changed turns `a` into `b`.
    static func oneEditApart(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 || a == b { return false }
        var i = 0, j = 0, edits = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if x.count > y.count { i += 1 } else if x.count < y.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (x.count - i) + (y.count - j) <= 1
    }
}
