import SwiftUI
import UIKit

/// Bussin opens in dark mode. Riders can switch to light at the bottom of Home,
/// and the choice is saved on the phone.
enum Appearance: String, CaseIterable, Identifiable {
    case dark, light

    static let storageKey = "appearance"
    static let standard: Appearance = .dark

    var id: String { rawValue }
    var title: String { self == .dark ? "Dark" : "Light" }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
    var interfaceStyle: UIUserInterfaceStyle { self == .dark ? .dark : .light }

    /// Sets the choice on Bussin's windows. A window holds the map and every sheet shown over it,
    /// so this one switch reaches the panel too. SwiftUI's `preferredColorScheme` on the map screen
    /// didn't: the panel is a sheet that never closes, and it kept whichever mode the app opened in.
    @MainActor func applyToWindows() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = interfaceStyle }
        }
    }
}
