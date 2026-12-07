import SwiftUI

@main
struct BussinApp: App {
    init() { Analytics.start() }
    var body: some Scene {
        WindowGroup {
            // Light or dark is set on the window, not with preferredColorScheme, so the
            // always-open panel follows the switch along with the map (see Appearance).
            MapScreen()
                .modifier(FollowAppearance())
        }
    }
}

/// Puts the rider's Light/Dark choice on the window at launch and every time it changes.
/// It watches the setting from inside a view: watched from the App itself, SwiftUI reported
/// only the first change, so Light worked and switching back to Dark did nothing (Dec 7).
private struct FollowAppearance: ViewModifier {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.standard

    func body(content: Content) -> some View {
        content
            .onAppear { appearance.applyToWindows() }
            .onChange(of: appearance) { _, new in new.applyToWindows() }
    }
}
