import SwiftUI

@main
struct WeatherApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.default

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { appearance.apply() }
        }
    }
}
