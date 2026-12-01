import Foundation

/// The routes you've turned off on Home because you don't ride them. They stay on the map, thin
/// and gray, like the MTA app's "other lines in gray", and their buses fade. Trips and arrival
/// times still use every route, so you never miss a faster bus.
///
/// Stored as letters ("C,W") rather than Passio's route numbers, which can change.
enum MyRoutes {
    static let storageKey = "routesOff"

    static func off(_ stored: String) -> Set<String> {
        Set(stored.split(separator: ",").map(String.init))
    }

    static func toggled(_ letter: String, in stored: String) -> String {
        var letters = off(stored)
        if letters.contains(letter) { letters.remove(letter) } else { letters.insert(letter) }
        return letters.sorted().joined(separator: ",")
    }
}
