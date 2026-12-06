import SwiftUI

/// Central color tokens — each backed by an Asset Catalog color set with Light + Dark
/// variants so dark mode is automatic. Never use raw `Color(red:…)` literals in views.
enum Theme {
    static let accent = Color("Accent")      // brand / selected-tab color
    static let card   = Color("Card")        // grouped-card surface
    static let bg     = Color("Background")  // screen background
    /// Secondary text (labels, captions, units). Darker than the system
    /// `.secondary` grey in Light and brighter in Dark, so it stays readable on
    /// the white / dark-blue cards (WCAG AA or better on both).
    static let subtext = Color("SubText")
    /// Hairline around cards: barely there in Light, a soft light-blue edge in Dark
    /// so navy cards stand clear of the dark page.
    static let cardBorder = Color("CardBorder")

    /// Weather-symbol tint. Multicolor SF Symbols draw clouds white, which
    /// vanished on the white card, so every condition symbol gets a colour.
    static func symbolTint(for symbol: String) -> Color {
        if symbol.contains("rain") || symbol.contains("drizzle") || symbol.contains("snow")
            || symbol.contains("bolt") { return .blue }
        if symbol.contains("sun") { return .orange }
        if symbol.contains("moon") { return .indigo }
        return Color(red: 0.45, green: 0.52, blue: 0.62)   // cloud / fog slate
    }

    /// Standard rounded surface used for the grouped-card look across the app.
    static let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    // MARK: Weather-concept sky gradients

    /// Sky gradient matched to the loaded weather (weather-concept theme); a clear
    /// sky before anything has loaded.
    /// Light/dark comes from the app theme (light blue / dark blue), not the place's
    /// local day or night, so the Weather tab matches every other tab.
    /// In Dark the sky is always deep navy (the app's dark blue): the grey
    /// "overcast night" tones were close to the navy cards and washed them out.
    static func sky(for result: WeatherResult?, dark: Bool) -> LinearGradient {
        let colors = dark
            ? [Color(red: 0.027, green: 0.059, blue: 0.149), Color(red: 0.055, green: 0.106, blue: 0.231)]
            : skyColors(code: result?.current.weatherCode ?? 0, isDay: true)
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    /// The only place raw color literals are allowed — sky tones are inherently
    /// literal and shared by light + dark mode (the sky *is* the theme).
    private static func skyColors(code: Int, isDay: Bool) -> [Color] {
        switch code {
        case 0, 1:                       // clear
            return isDay
                ? [Color(red: 0.18, green: 0.51, blue: 0.94), Color(red: 0.55, green: 0.81, blue: 1.0)]
                : [Color(red: 0.04, green: 0.06, blue: 0.22), Color(red: 0.16, green: 0.21, blue: 0.44)]
        case 2:                          // partly cloudy
            return isDay
                ? [Color(red: 0.33, green: 0.56, blue: 0.86), Color(red: 0.66, green: 0.78, blue: 0.92)]
                : [Color(red: 0.09, green: 0.12, blue: 0.28), Color(red: 0.24, green: 0.29, blue: 0.46)]
        case 3, 45, 48:                  // overcast / fog
            return isDay
                ? [Color(red: 0.47, green: 0.54, blue: 0.64), Color(red: 0.70, green: 0.75, blue: 0.82)]
                : [Color(red: 0.15, green: 0.17, blue: 0.23), Color(red: 0.28, green: 0.31, blue: 0.38)]
        case 51...67, 80...82:           // drizzle / rain / showers
            return isDay
                ? [Color(red: 0.29, green: 0.38, blue: 0.53), Color(red: 0.51, green: 0.60, blue: 0.72)]
                : [Color(red: 0.08, green: 0.11, blue: 0.20), Color(red: 0.20, green: 0.25, blue: 0.36)]
        case 71...77, 85, 86:            // snow
            return isDay
                ? [Color(red: 0.60, green: 0.70, blue: 0.82), Color(red: 0.85, green: 0.90, blue: 0.96)]
                : [Color(red: 0.18, green: 0.22, blue: 0.32), Color(red: 0.38, green: 0.44, blue: 0.55)]
        case 95...99:                    // thunderstorm
            return isDay
                ? [Color(red: 0.23, green: 0.24, blue: 0.38), Color(red: 0.43, green: 0.42, blue: 0.56)]
                : [Color(red: 0.07, green: 0.06, blue: 0.16), Color(red: 0.21, green: 0.18, blue: 0.34)]
        default:
            return isDay
                ? [Color(red: 0.35, green: 0.62, blue: 0.95), Color(red: 0.62, green: 0.83, blue: 1.0)]
                : [Color(red: 0.06, green: 0.08, blue: 0.24), Color(red: 0.18, green: 0.23, blue: 0.42)]
        }
    }
}

extension View {
    /// Wrap a view group in the house-style rounded card surface.
    func cardSurface() -> some View {
        self
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: Theme.cardShape)
            .overlay(Theme.cardShape.strokeBorder(Theme.cardBorder, lineWidth: 1))
    }

    /// Solid card used on top of the weather sky gradient: white in Light, the
    /// dark-blue card colour in Dark, so text stays crisp over any sky.
    /// (A see-through material let the grey sky through and washed out the text.)
    func skyCardSurface() -> some View {
        self
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: Theme.cardShape)
            .overlay(Theme.cardShape.strokeBorder(Theme.cardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }
}

// MARK: - Appearance setting (Light / Dark / System, default Light)

/// The user's theme choice, stored in UserDefaults under `appearance`.
enum Appearance: String, CaseIterable, Identifiable {
    case light, dark, system

    static let storageKey = "appearance"
    static let `default` = Appearance.light

    var id: Self { self }

    var title: String {
        switch self {
        case .light:  return "Light"
        case .dark:   return "Dark"
        case .system: return "System"
        }
    }

    var symbol: String {
        switch self {
        case .light:  return "sun.max.fill"
        case .dark:   return "moon.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .light:  return .light
        case .dark:   return .dark
        case .system: return .unspecified
        }
    }

    /// Applied at the window level (not `preferredColorScheme`), so going back to
    /// System follows the device again straight away, maps and sheets included.
    /// `WindowAppearance` sets it on the app's own window as soon as that window
    /// exists; this covers any other window (e.g. a second iPad window).
    func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

/// Puts the theme on the window this view lives in, the moment it is attached.
/// At launch the root view's `onAppear` can run before its window is listed in
/// the scene, so a scene-wide `apply()` alone left the app following the device
/// (a dark-mode phone showed dark World Time with the theme set to Light).
struct WindowAppearance: UIViewRepresentable {
    let appearance: Appearance

    func makeUIView(context: Context) -> Probe { Probe(appearance: appearance) }

    func updateUIView(_ view: Probe, context: Context) {
        view.appearance = appearance
        view.applyToWindow()
        appearance.apply()
    }

    final class Probe: UIView {
        var appearance: Appearance
        init(appearance: Appearance) {
            self.appearance = appearance
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyToWindow()
        }

        func applyToWindow() { window?.overrideUserInterfaceStyle = appearance.style }
    }
}
