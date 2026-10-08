import Foundation
import Observation
import CoreLocation

@MainActor
@Observable
final class WeatherViewModel {
    enum State {
        case idle
        case loading
        case loaded(WeatherResult)
        case failed(String)
    }

    var query: String = ""
    private(set) var state: State = .idle
    /// PSI (Singapore) or US AQI for the loaded place; nil while loading or unavailable.
    private(set) var airQuality: AirQualityReport?

    private let service: WeatherService
    private let airService = AirQualityService()
    private let locationProvider = LocationProvider()
    private var didAutoLocate = false

    init(service: WeatherService = WeatherService()) { self.service = service }

    var result: WeatherResult? {
        if case let .loaded(r) = state { return r }
        return nil
    }

    func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state = .loading
        airQuality = nil
        do {
            let result = try await service.weather(for: trimmed)
            state = .loaded(result)
            await loadAirQuality(for: result.place)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            state = .failed(message)
        }
    }

    /// Detect the device's location and load its weather. When `quietly` is true
    /// (the launch-time auto attempt) a failure falls back to the idle hint
    /// instead of an error card.
    func locateMe(quietly: Bool = false) async {
        state = .loading
        airQuality = nil
        do {
            let location = try await locationProvider.currentLocation()
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            let name = placemark?.locality ?? placemark?.subAdministrativeArea
                ?? placemark?.name ?? "My Location"
            // Drop 2–3 letter region codes ("SG", "TX") and admin areas that just
            // repeat the city — they read as noise in the subtitle.
            let admin = placemark?.administrativeArea.flatMap { $0.count > 3 && $0 != name ? $0 : nil }
            let place = GeoPlace(
                id: -1,
                name: name,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                country: placemark?.country,
                admin1: admin,
                countryCode: placemark?.isoCountryCode)
            let result = try await service.currentWeather(for: place)
            query = place.name
            state = .loaded(result)
            await loadAirQuality(for: place)
        } catch {
            if quietly {
                state = .idle
            } else {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                state = .failed(message)
            }
        }
    }

    /// Air quality is a bonus on top of the weather: failures just hide the card.
    private func loadAirQuality(for place: GeoPlace) async {
        let report = try? await airService.report(for: place)
        // Ignore a late answer for a place the user has already moved on from.
        guard let current = result?.place, current.latitude == place.latitude,
              current.longitude == place.longitude else { return }
        airQuality = report
    }

    /// Launch-time behaviour: try the current location once, silently.
    func autoLocateIfNeeded() async {
        guard !didAutoLocate, case .idle = state else { return }
        didAutoLocate = true
        await locateMe(quietly: true)
    }
}
