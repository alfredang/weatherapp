import SwiftUI

// MARK: - Model

struct WorldCity: Identifiable, Codable, Hashable {
    let name: String
    let country: String
    let timeZoneID: String
    /// For the city's weather. Optional so lists saved before coordinates were kept still decode.
    var latitude: Double? = nil
    var longitude: Double? = nil

    /// Name + zone, so several cities in one zone (Shanghai, Chongqing) can coexist.
    var id: String { "\(name)|\(timeZoneID)" }
    var timeZone: TimeZone? { TimeZone(identifier: timeZoneID) }
}

extension WorldCity {
    /// A city found by the worldwide search; nil when the result has no valid time zone.
    init?(place: GeoPlace) {
        guard let tz = place.timezone, TimeZone(identifier: tz) != nil else { return nil }
        self.init(name: place.name,
                  country: [place.admin1, place.country]
                      .compactMap { $0 }
                      .filter { $0 != place.name }
                      .joined(separator: ", "),
                  timeZoneID: tz,
                  latitude: place.latitude,
                  longitude: place.longitude)
    }

    /// Coordinates for the weather lookup: saved ones, else the catalog entry's.
    var coordinate: (latitude: Double, longitude: Double)? {
        if let latitude, let longitude { return (latitude, longitude) }
        guard let match = WorldCityCatalog.all.first(where: { $0.id == id }),
              let lat = match.latitude, let lon = match.longitude else { return nil }
        return (lat, lon)
    }
}

// MARK: - Weather per city

/// Current temperature + condition for one world-clock city.
struct CityWeather {
    let temperature: Double
    let condition: WeatherCondition

    var temperatureText: String { "\(Int(temperature.rounded()))°" }
}

/// Fetches current weather for every world-clock city (Open-Meteo), refreshed every 15 min.
@MainActor
@Observable
final class WorldWeatherStore {
    private(set) var weather: [String: CityWeather] = [:]
    private var fetchedAt: [String: Date] = [:]
    private let service = WeatherService()
    private static let maxAge: TimeInterval = 15 * 60

    func refresh(_ cities: [WorldCity]) async {
        let stale = cities.filter { city in
            guard let at = fetchedAt[city.id] else { return true }
            return Date().timeIntervalSince(at) > Self.maxAge
        }
        await withTaskGroup(of: (String, CityWeather?).self) { group in
            for city in stale {
                group.addTask { [service] in (city.id, await Self.fetch(city, service)) }
            }
            for await (id, result) in group {
                guard let result else { continue }
                weather[id] = result
                fetchedAt[id] = Date()
            }
        }
    }

    private nonisolated static func fetch(_ city: WorldCity, _ service: WeatherService) async -> CityWeather? {
        var place: GeoPlace?
        if let c = city.coordinate {
            place = GeoPlace(id: -1, name: city.name, latitude: c.latitude, longitude: c.longitude,
                             country: nil, admin1: nil)
        } else {
            // A city saved without coordinates: find it again, in the same time zone.
            let matches = (try? await service.searchPlaces(city.name, count: 10)) ?? []
            place = matches.first { $0.timezone == city.timeZoneID }
        }
        guard let place, let result = try? await service.currentWeather(for: place) else { return nil }
        return CityWeather(temperature: result.current.temperature, condition: result.condition)
    }
}

enum WorldCityCatalog {
    static let all: [WorldCity] = [
        .init(name: "Singapore",     country: "Singapore",            timeZoneID: "Asia/Singapore", latitude: 1.29, longitude: 103.85),
        .init(name: "Kuala Lumpur",  country: "Malaysia",             timeZoneID: "Asia/Kuala_Lumpur", latitude: 3.139, longitude: 101.687),
        .init(name: "Jakarta",       country: "Indonesia",            timeZoneID: "Asia/Jakarta", latitude: -6.2, longitude: 106.845),
        .init(name: "Bangkok",       country: "Thailand",             timeZoneID: "Asia/Bangkok", latitude: 13.756, longitude: 100.502),
        .init(name: "Hong Kong",     country: "China",                timeZoneID: "Asia/Hong_Kong", latitude: 22.32, longitude: 114.17),
        .init(name: "Beijing",       country: "China",                timeZoneID: "Asia/Shanghai", latitude: 39.904, longitude: 116.407),
        .init(name: "Shanghai",      country: "China",                timeZoneID: "Asia/Shanghai", latitude: 31.23, longitude: 121.474),
        .init(name: "Chongqing",     country: "China",                timeZoneID: "Asia/Shanghai", latitude: 29.563, longitude: 106.551),
        .init(name: "Guangzhou",     country: "China",                timeZoneID: "Asia/Shanghai", latitude: 23.129, longitude: 113.264),
        .init(name: "Shenzhen",      country: "China",                timeZoneID: "Asia/Shanghai", latitude: 22.543, longitude: 114.058),
        .init(name: "Chengdu",       country: "China",                timeZoneID: "Asia/Shanghai", latitude: 30.573, longitude: 104.066),
        .init(name: "Tokyo",         country: "Japan",                timeZoneID: "Asia/Tokyo", latitude: 35.69, longitude: 139.692),
        .init(name: "Seoul",         country: "South Korea",          timeZoneID: "Asia/Seoul", latitude: 37.566, longitude: 126.978),
        .init(name: "Taipei",        country: "Taiwan",               timeZoneID: "Asia/Taipei", latitude: 25.033, longitude: 121.565),
        .init(name: "Manila",        country: "Philippines",          timeZoneID: "Asia/Manila", latitude: 14.599, longitude: 120.984),
        .init(name: "Mumbai",        country: "India",                timeZoneID: "Asia/Kolkata", latitude: 19.076, longitude: 72.878),
        .init(name: "Dubai",         country: "United Arab Emirates", timeZoneID: "Asia/Dubai", latitude: 25.205, longitude: 55.271),
        .init(name: "Istanbul",      country: "Türkiye",              timeZoneID: "Europe/Istanbul", latitude: 41.008, longitude: 28.978),
        .init(name: "Moscow",        country: "Russia",               timeZoneID: "Europe/Moscow", latitude: 55.756, longitude: 37.617),
        .init(name: "Berlin",        country: "Germany",              timeZoneID: "Europe/Berlin", latitude: 52.52, longitude: 13.405),
        .init(name: "Paris",         country: "France",               timeZoneID: "Europe/Paris", latitude: 48.857, longitude: 2.352),
        .init(name: "London",        country: "United Kingdom",       timeZoneID: "Europe/London", latitude: 51.507, longitude: -0.128),
        .init(name: "New York",      country: "United States",        timeZoneID: "America/New_York", latitude: 40.713, longitude: -74.006),
        .init(name: "Toronto",       country: "Canada",               timeZoneID: "America/Toronto", latitude: 43.653, longitude: -79.383),
        .init(name: "Chicago",       country: "United States",        timeZoneID: "America/Chicago", latitude: 41.878, longitude: -87.63),
        .init(name: "Denver",        country: "United States",        timeZoneID: "America/Denver", latitude: 39.739, longitude: -104.99),
        .init(name: "Los Angeles",   country: "United States",        timeZoneID: "America/Los_Angeles", latitude: 34.052, longitude: -118.244),
        .init(name: "Vancouver",     country: "Canada",               timeZoneID: "America/Vancouver", latitude: 49.283, longitude: -123.121),
        .init(name: "Mexico City",   country: "Mexico",               timeZoneID: "America/Mexico_City", latitude: 19.433, longitude: -99.133),
        .init(name: "São Paulo",     country: "Brazil",               timeZoneID: "America/Sao_Paulo", latitude: -23.55, longitude: -46.633),
        .init(name: "Cairo",         country: "Egypt",                timeZoneID: "Africa/Cairo", latitude: 30.044, longitude: 31.236),
        .init(name: "Nairobi",       country: "Kenya",                timeZoneID: "Africa/Nairobi", latitude: -1.292, longitude: 36.822),
        .init(name: "Johannesburg",  country: "South Africa",         timeZoneID: "Africa/Johannesburg", latitude: -26.204, longitude: 28.047),
        .init(name: "Sydney",        country: "Australia",            timeZoneID: "Australia/Sydney", latitude: -33.869, longitude: 151.209),
        .init(name: "Melbourne",     country: "Australia",            timeZoneID: "Australia/Melbourne", latitude: -37.814, longitude: 144.963),
        .init(name: "Auckland",      country: "New Zealand",          timeZoneID: "Pacific/Auckland", latitude: -36.848, longitude: 174.763),
        .init(name: "Honolulu",      country: "United States",        timeZoneID: "Pacific/Honolulu", latitude: 21.307, longitude: -157.858),
    ]

    static let defaultIDs = [
        "Asia/Singapore", "Europe/London", "America/New_York", "Asia/Tokyo", "Australia/Sydney",
    ]
}

/// Persists the user's world-clock city list in UserDefaults.
@MainActor
@Observable
final class WorldClockStore {
    /// Full city records (JSON), so searched cities outside the catalog survive relaunch.
    private static let storageKey = "worldClockCities"
    /// v1.1–1.3 stored only time-zone IDs that pointed into the catalog.
    private static let legacyKey = "worldClockCityIDs"

    var cities: [WorldCity] {
        didSet { save() }
    }

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([WorldCity].self, from: data) {
            cities = saved
        } else {
            let ids = defaults.stringArray(forKey: Self.legacyKey) ?? WorldCityCatalog.defaultIDs
            cities = ids.compactMap { id in WorldCityCatalog.all.first { $0.timeZoneID == id } }
        }
    }

    func contains(_ city: WorldCity) -> Bool { cities.contains { $0.id == city.id } }

    func add(_ city: WorldCity) {
        guard !contains(city) else { return }
        cities.append(city)
    }

    func remove(atOffsets offsets: IndexSet) { cities.remove(atOffsets: offsets) }
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        cities.move(fromOffsets: source, toOffset: destination)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(cities) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

// MARK: - View

/// World Time tab: live clocks for the user's chosen cities.
struct WorldClockView: View {
    @State private var store = WorldClockStore()
    @State private var weather = WorldWeatherStore()
    @State private var showingPicker = false

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                List {
                    ForEach(store.cities) { city in
                        WorldClockRow(city: city, now: context.date, weather: weather.weather[city.id])
                            .listRowBackground(Theme.card)
                    }
                    .onDelete { store.remove(atOffsets: $0) }
                    .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                }
                .scrollContentBackground(.hidden)
                .refreshable { await weather.refresh(store.cities) }
            }
            // Re-runs when a city is added/removed; stale entries (>15 min) are refetched.
            .task(id: store.cities.map(\.id)) { await weather.refresh(store.cities) }
            .background(Theme.bg)
            .navigationTitle("World Time")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingPicker = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a city")
                }
            }
            .sheet(isPresented: $showingPicker) {
                CityPicker(store: store)
            }
            .overlay {
                if store.cities.isEmpty {
                    ContentUnavailableView("No cities yet",
                                           systemImage: "globe",
                                           description: Text("Tap + to add a city and see its local time."))
                }
            }
        }
    }
}

private struct WorldClockRow: View {
    /// Same colours as the Android row: sun yellow, moon indigo, rain/snow blue, else grey.
    static func tint(for symbol: String) -> Color {
        if symbol.contains("rain") || symbol.contains("drizzle") || symbol.contains("snow")
            || symbol.contains("bolt") { return .blue }
        if symbol.contains("sun") { return .orange }
        if symbol.contains("moon") { return .indigo }
        return .gray
    }

    let city: WorldCity
    let now: Date
    let weather: CityWeather?

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                if let weather {
                    // Multicolor draws clouds and moons white, invisible on the card.
                    Image(systemName: weather.condition.symbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Self.tint(for: weather.condition.symbol))
                        .font(.title3)
                    Text(weather.temperatureText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                } else {
                    // Until the weather loads (or offline): day/night only.
                    Image(systemName: isDaytime ? "sun.max.fill" : "moon.stars.fill")
                        .font(.title3)
                        .foregroundStyle(isDaytime ? .yellow : .indigo)
                }
            }
            .frame(width: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(city.name).font(.headline)
                if let weather {
                    Text(weather.condition.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text("\(city.country) · \(offsetText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(timeText)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(dayText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var tz: TimeZone { city.timeZone ?? .current }

    private var localHour: Int {
        var calendar = Calendar.current
        calendar.timeZone = tz
        return calendar.component(.hour, from: now)
    }
    private var isDaytime: Bool { (6..<18).contains(localHour) }

    private var timeText: String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = tz
        return now.formatted(style)
    }

    private var dayText: String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = tz
        return now.formatted(style)
    }

    /// Difference vs the device's zone, e.g. "+8h", "−4.5h", "Same time".
    private var offsetText: String {
        let seconds = tz.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)
        if seconds == 0 { return "Same time" }
        let hours = Double(seconds) / 3600
        let value = hours == hours.rounded() ? String(Int(hours)) : String(format: "%.1f", hours)
        return (seconds > 0 ? "+" : "") + value + "h"
    }
}

// MARK: - Add-city sheet

/// Popular cities, filtered as you type, plus a worldwide search (Open-Meteo
/// geocoding) so any city or town can be added, e.g. Chongqing or Ipoh.
private struct CityPicker: View {
    let store: WorldClockStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var results: [WorldCity] = []
    @State private var isSearching = false
    @State private var searchFailed = false

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var popular: [WorldCity] {
        let remaining = WorldCityCatalog.all.filter { !store.contains($0) }
        guard !query.isEmpty else { return remaining }
        return remaining.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.country.localizedCaseInsensitiveContains(query)
        }
    }

    /// Worldwide matches not already shown under Popular or already added.
    private var worldwide: [WorldCity] {
        results.filter { city in
            !store.contains(city) && !popular.contains { $0.id == city.id }
        }
    }

    /// Hide the worldwide section when it would only repeat the Popular matches.
    private var showsWorldwideSection: Bool {
        guard !query.isEmpty else { return false }
        return isSearching || searchFailed || !worldwide.isEmpty
            || (popular.isEmpty && query.count >= 2)
    }

    var body: some View {
        NavigationStack {
            List {
                if !popular.isEmpty {
                    Section(query.isEmpty ? "Popular cities" : "Popular") {
                        ForEach(popular) { row($0) }
                    }
                    .listRowBackground(Theme.card)
                }
                if showsWorldwideSection {
                    Section("All cities") {
                        if isSearching && worldwide.isEmpty {
                            HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
                        } else if searchFailed {
                            Text("Couldn't search right now. Check your connection.")
                                .foregroundStyle(.secondary)
                        } else if worldwide.isEmpty && popular.isEmpty && query.count >= 2 {
                            Text("No cities found for \"\(query)\"").foregroundStyle(.secondary)
                        } else {
                            ForEach(worldwide) { row($0) }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .searchable(text: $search,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search any city")
            .autocorrectionDisabled()
            .task(id: query) { await runSearch(query) }
            .navigationTitle("Add City")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ city: WorldCity) -> some View {
        Button {
            store.add(city)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(city.name).font(.body).foregroundStyle(.primary)
                Text(city.country).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Debounced worldwide lookup; `.task(id:)` cancels it when the text changes.
    private func runSearch(_ text: String) async {
        searchFailed = false
        guard text.count >= 2 else { results = []; isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            let places = try await WeatherService().searchPlaces(text, count: 15)
            guard !Task.isCancelled else { return }
            var seen = Set<String>()
            results = places.compactMap(WorldCity.init(place:)).filter { seen.insert($0.id).inserted }
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            searchFailed = true
        }
        isSearching = false
    }
}

#Preview { WorldClockView() }
#Preview("Dark") { WorldClockView().preferredColorScheme(.dark) }
