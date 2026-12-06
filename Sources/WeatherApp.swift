import SwiftUI

@main
struct WeatherApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.default

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .background(WindowAppearance(appearance: appearance))
        }
    }
}
