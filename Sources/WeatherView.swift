import SwiftUI

/// Home tab: search a city/place and show its current weather (Open-Meteo) and,
/// in Singapore, the PSI air quality.
struct WeatherView: View {
    @State private var model = WeatherViewModel()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                HeroBanner(title: "Weather", topInset: geo.safeAreaInsets.top)
                VStack(alignment: .leading, spacing: 20) {
                    searchField

                    switch model.state {
                    case .idle:
                        hint
                    case .loading:
                        ProgressView("Fetching weather…")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(maxWidth: .infinity, minHeight: 160)
                    case .failed(let message):
                        errorCard(message)
                    case .loaded(let result):
                        WeatherCard(result: result)
                        if let air = model.airQuality {
                            AirQualityCard(report: air)
                        }
                    }
                }
                .padding(20)
                }
            }
            .ignoresSafeArea(edges: .top)
            }
            .background(Theme.sky(for: model.result, dark: colorScheme == .dark).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .task { await model.autoLocateIfNeeded() }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.subtext)
            TextField("Enter a city or place", text: $model.query)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { Task { await model.search() } }
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.subtext)
                }
                .accessibilityLabel("Clear search")
            }
            Divider().frame(height: 20)
            Button { Task { await model.locateMe() } } label: {
                Image(systemName: "location.fill").foregroundStyle(Theme.accent)
            }
            .accessibilityLabel("Use my current location")
        }
        .padding(14)
        .background(Theme.card, in: Theme.cardShape)
        .overlay(Theme.cardShape.strokeBorder(Theme.cardBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
    }

    private var hint: some View {
        VStack(spacing: 12) {
            Image(systemName: "cloud.sun.fill")
                .font(.system(size: 52))
                .symbolRenderingMode(.multicolor)
            Text("Search for a place — or tap \(Image(systemName: "location.fill")) to use your current location — to see its weather and local time.")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.callout)
        }
        .skyCardSurface()
    }
}

// MARK: - Hero banner

/// Colourful city-skyline illustration (sun, clouds, buildings) that replaces the
/// navigation title. It runs under the status bar and scrolls with the content.
/// Source art: art/hero_city.svg (shared with the Android app).
struct HeroBanner: View {
    let title: String
    let topInset: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Taller on iPad so the wide art still shows the sun and the whole skyline.
    private var height: CGFloat { topInset + (sizeClass == .regular ? 300 : 190) }

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                Image("HeroCity")
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
            .overlay {
                // Dim the daytime art a little in dark mode.
                if colorScheme == .dark { Color.black.opacity(0.28) }
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                .padding(.top, topInset + 10)
                .padding(.leading, 20)
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28,
                                              style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
    }
}

// MARK: - Weather card

private struct WeatherCard: View {
    let result: WeatherResult

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.place.name).font(.title2.bold())
                    if let sub = subtitle {
                        Text(sub).font(.subheadline).foregroundStyle(Theme.subtext)
                    }
                }
                Spacer()
                Image(systemName: result.condition.symbol)
                    .font(.system(size: 44))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Theme.symbolTint(for: result.condition.symbol))
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(temperatureText).font(.system(size: 60, weight: .thin))
                Text(result.condition.label).font(.headline).foregroundStyle(Theme.subtext)
            }

            if let tz = result.timeZone {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label(Self.localTime(context.date, in: tz), systemImage: "clock.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.subtext)
                        .monospacedDigit()
                }
                .accessibilityLabel("Local time")
            }

            Divider()

            HStack {
                metric("thermometer.medium", "Feels like",
                       format(result.current.apparentTemperature, result.units.temperature))
                Spacer()
                metric("humidity.fill", "Humidity", "\(result.current.humidity)%")
                Spacer()
                metric("wind", "Wind",
                       "\(Int(result.current.windSpeed.rounded())) \(result.units.windSpeed)")
            }
        }
        .skyCardSurface()
    }

    /// "Thu, 3 Jul, 2:41:07 pm" rendered in the place's own time zone.
    private static func localTime(_ date: Date, in tz: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime
            .weekday(.abbreviated).day().month(.abbreviated)
            .hour().minute().second()
        style.timeZone = tz
        return date.formatted(style)
    }

    private var subtitle: String? {
        [result.place.admin1, result.place.country].compactMap { $0 }.joined(separator: ", ").nonEmpty
    }
    private var temperatureText: String {
        format(result.current.temperature, result.units.temperature)
    }
    private func format(_ value: Double, _ unit: String) -> String {
        "\(Int(value.rounded()))\(unit)"
    }

    private func metric(_ symbol: String, _ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(Theme.accent)
            Text(value).font(.subheadline.weight(.semibold))
            Text(label).font(.caption).foregroundStyle(Theme.subtext)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Air quality (PSI / AQI)

private struct AirQualityCard: View {
    let report: AirQualityReport

    var body: some View {
        let band = report.band
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(report.title, systemImage: "aqi.medium")
                    .font(.headline)
                Spacer()
                if let updated = report.updated {
                    Text(updated, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.subtext)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(report.value)")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(band.label)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(band.color.opacity(0.25), in: Capsule())
                    .overlay(Capsule().stroke(band.color, lineWidth: 1))
            }
            .accessibilityElement(children: .combine)

            Gauge(value: min(Double(report.value), report.gaugeMax), in: 0...report.gaugeMax) {}
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(band.color)
                .accessibilityHidden(true)

            if let detail = detailText {
                Text(detail).font(.subheadline).foregroundStyle(Theme.subtext)
            }
            Text(band.advice).font(.callout)

            if !report.regions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(report.regions) { region in
                        let regionBand = AirQualityBand(value: region.value, scale: report.scale)
                        VStack(spacing: 2) {
                            Text("\(region.value)").font(.subheadline.weight(.semibold)).monospacedDigit()
                            Text(region.name).font(.caption2).foregroundStyle(Theme.subtext)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(regionBand.color.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Text(report.sourceText).font(.caption2).foregroundStyle(Theme.subtext)
        }
        .skyCardSurface()
    }

    /// "West region · PM2.5 109 µg/m³"
    private var detailText: String? {
        var parts: [String] = []
        if let region = report.regionName { parts.append("\(region) region") }
        if let pm = report.pm25 { parts.append("PM2.5 \(Int(pm.rounded())) µg/m³") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

#Preview { WeatherView() }
