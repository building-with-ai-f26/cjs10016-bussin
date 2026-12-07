import SwiftUI

@main
struct BussinApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.standard

    init() { Analytics.start() }
    var body: some Scene {
        WindowGroup {
            // Light or dark is set on the window, not with preferredColorScheme, so the
            // always-open panel follows the switch along with the map (see Appearance).
            MapScreen()
                .onAppear { appearance.applyToWindows() }
                .onChange(of: appearance) { appearance.applyToWindows() }
        }
    }
}
