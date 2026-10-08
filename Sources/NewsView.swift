import SwiftUI
import CoreLocation
import Observation

// MARK: - View model

@MainActor
@Observable
final class NewsViewModel {
    private(set) var alerts: [HazardAlert] = []
    private(set) var articles: [NewsArticle] = []
    private(set) var placeName = "Singapore"
    private(set) var isLoading = false
    private(set) var alertsFailed = false
    private(set) var lastUpdated: Date?

    private let service = NewsService()
    private let locationProvider = LocationProvider()

    /// Singapore is the default "local" area when location is unavailable.
    private static let singapore = CLLocationCoordinate2D(latitude: 1.3521, longitude: 103.8198)

    func loadIfNeeded() async {
        guard lastUpdated == nil, !isLoading else { return }
        await refresh()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        var coordinate = Self.singapore
        var countryCode: String? = "SG"
        if let location = try? await locationProvider.currentLocation() {
            coordinate = location.coordinate
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            countryCode = placemark?.isoCountryCode
            placeName = placemark?.locality ?? placemark?.country ?? "your location"
        }
        let here = coordinate, code = countryCode
        let inSingapore = GeoPlace(id: -1, name: placeName, latitude: here.latitude,
                                   longitude: here.longitude, country: nil, admin1: nil,
                                   countryCode: code).isInSingapore

        async let news = service.weatherNews()
        async let flood: [HazardAlert]? = inSingapore ? try? service.singaporeFloodAlerts() : []
        async let disasters: [HazardAlert]? = try? service.disasterAlerts(near: here, countryCode: code)
        let (floodAlerts, disasterAlerts) = await (flood, disasters)
        articles = await news
        alerts = (floodAlerts ?? []) + (disasterAlerts ?? []).prefix(6)
        alertsFailed = floodAlerts == nil && disasterAlerts == nil
        lastUpdated = .now
    }
}

// MARK: - View

/// News tab: official flood / severe-weather alerts near the user, then weather headlines.
struct NewsView: View {
    @State private var model = NewsViewModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if model.alerts.isEmpty {
                        if model.isLoading && model.lastUpdated == nil {
                            loadingRow
                        } else if model.alertsFailed {
                            Label("Alerts are unavailable right now. Pull to refresh.",
                                  systemImage: "wifi.exclamationmark")
                                .foregroundStyle(.secondary)
                        } else {
                            Label("No flood or severe-weather alerts near \(model.placeName).",
                                  systemImage: "checkmark.shield.fill")
                                .foregroundStyle(.green)
                        }
                    } else {
                        ForEach(model.alerts) { AlertRow(alert: $0) }
                    }
                } header: {
                    Text("Alerts near \(model.placeName)")
                } footer: {
                    Text("Flood alerts from PUB (data.gov.sg). Floods, cyclones, droughts and wildfires from GDACS.")
                }

                Section {
                    if model.articles.isEmpty {
                        if model.isLoading && model.lastUpdated == nil {
                            loadingRow
                        } else {
                            Text("No weather headlines right now.").foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(model.articles) { ArticleRow(article: $0) }
                    }
                } header: {
                    Text("Weather news · Singapore & Asia")
                } footer: {
                    if let updated = model.lastUpdated {
                        Text("Headlines from CNA and The Straits Times. Updated \(updated.formatted(date: .omitted, time: .shortened)).")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("News")
            .refreshable { await model.refresh() }
            .task { await model.loadIfNeeded() }
        }
    }

    private var loadingRow: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .listRowBackground(Color.clear)
    }
}

// MARK: - Rows

private struct AlertRow: View {
    let alert: HazardAlert

    var body: some View {
        let content = HStack(alignment: .top, spacing: 12) {
            Image(systemName: alert.kind.symbol)
                .font(.title3)
                .foregroundStyle(levelColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(alert.title).font(.subheadline.weight(.semibold))
                if let detail = alert.detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Text(metaText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)

        if let url = alert.url {
            Link(destination: url) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }

    private var levelColor: Color {
        switch alert.level {
        case .red:    return .red
        case .orange: return .orange
        case .green:  return .green
        case .info:   return Theme.accent
        }
    }

    /// "GDACS · Orange alert · 420 km away · 3 days ago"
    private var metaText: String {
        var parts = [alert.source]
        switch alert.level {
        case .red:    parts.append("Red alert")
        case .orange: parts.append("Orange alert")
        case .green:  parts.append("Green alert")
        case .info:   break
        }
        if let km = alert.distanceKm {
            parts.append("\(Int(km.rounded()).formatted()) km away")
        }
        if let issued = alert.issued {
            parts.append(issued.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }
}

private struct ArticleRow: View {
    let article: NewsArticle

    var body: some View {
        Link(destination: article.link) {
            VStack(alignment: .leading, spacing: 4) {
                Text(article.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                if let summary = article.summary {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text(metaText).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the article in Safari")
    }

    private var metaText: String {
        guard let published = article.published else { return article.source }
        return "\(article.source) · \(published.formatted(.relative(presentation: .named)))"
    }
}

#Preview { NewsView() }
#Preview("Dark") { NewsView().preferredColorScheme(.dark) }
