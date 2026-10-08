import SwiftUI

/// Root bottom-tab navigation (house style): Weather + World Time + News + Feedback + About.
struct MainTabView: View {
    enum Tab: Int { case weather, worldTime, news, feedback, about }

    #if DEBUG
    // `-initialTab 2` on launch opens News — used to capture App Store screenshots.
    @State private var selection = Tab(rawValue: UserDefaults.standard.integer(forKey: "initialTab")) ?? .weather
    #else
    @State private var selection = Tab.weather
    #endif

    var body: some View {
        TabView(selection: $selection) {
            WeatherView()
                .tabItem { Label("Weather", systemImage: "cloud.sun.fill") }
                .tag(Tab.weather)
            WorldClockView()
                .tabItem { Label("World Time", systemImage: "globe") }
                .tag(Tab.worldTime)
            NewsView()
                .tabItem { Label("News", systemImage: "newspaper.fill") }
                .tag(Tab.news)
            FeedbackView()
                .tabItem { Label("Feedback", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(Tab.feedback)
            AboutView()
                .tabItem { Label("About", systemImage: "info.circle.fill") }
                .tag(Tab.about)
        }
        .tint(Theme.accent)
    }
}

#Preview { MainTabView() }
#Preview("Dark") { MainTabView().preferredColorScheme(.dark) }
