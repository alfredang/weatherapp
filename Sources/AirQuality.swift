import Foundation
import SwiftUI
import CoreLocation

// MARK: - Report

/// Air quality for one place: Singapore's official PSI (NEA) inside Singapore,
/// the US AQI from Open-Meteo everywhere else (and as a fallback).
struct AirQualityReport {
    enum Scale {
        case psi     // NEA 24-hour Pollutant Standards Index
        case usAQI   // US EPA Air Quality Index (Open-Meteo / CAMS model)
    }

    struct RegionReading: Identifiable {
        let name: String
        let value: Int
        var id: String { name }
    }

    let scale: Scale
    let value: Int
    let pm25: Double?             // µg/m³
    let regionName: String?       // nearest NEA region, e.g. "West"
    let regions: [RegionReading]  // all NEA regions (PSI only)
    let updated: Date?

    var band: AirQualityBand { AirQualityBand(value: value, scale: scale) }

    var title: String {
        switch scale {
        case .psi:   return "PSI (24-hour)"
        case .usAQI: return "Air Quality Index (US AQI)"
        }
    }

    var sourceText: String {
        switch scale {
        case .psi:   return "Source: National Environment Agency (NEA), data.gov.sg"
        case .usAQI: return "Source: Open-Meteo air quality (CAMS). PSI is reported for Singapore only."
        }
    }

    /// Upper end of the gauge — the start of the "hazardous" band on each scale.
    var gaugeMax: Double { 300 }
}

/// Health band for a PSI / AQI reading, with NEA's advice for healthy people.
struct AirQualityBand {
    let label: String
    let color: Color
    let advice: String

    init(value: Int, scale: AirQualityReport.Scale) {
        switch (scale, value) {
        case (_, ...50):
            self.init("Good", .green, "Air quality is good. Enjoy normal outdoor activities.")
        case (_, 51...100):
            self.init("Moderate", .yellow, "Normal activities are fine for most people.")
        case (.usAQI, 101...150):
            self.init("Unhealthy for sensitive groups", .orange,
                      "Sensitive groups should reduce prolonged or strenuous outdoor exertion.")
        case (.psi, 101...200), (.usAQI, 151...200):
            self.init("Unhealthy", .orange,
                      "Reduce prolonged or strenuous outdoor physical exertion.")
        case (_, 201...300):
            self.init("Very unhealthy", .red,
                      "Avoid prolonged or strenuous outdoor physical exertion.")
        default:
            self.init("Hazardous", .purple,
                      "Minimise outdoor activity. Follow official health advisories.")
        }
    }

    private init(_ label: String, _ color: Color, _ advice: String) {
        self.label = label
        self.color = color
        self.advice = advice
    }
}

// MARK: - Service

/// Fetches PSI from data.gov.sg (no key needed) and US AQI from Open-Meteo.
struct AirQualityService {
    private let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    private let psiURL = URL(string: "https://api-open.data.gov.sg/v2/real-time/api/psi")!
    private let openMeteoBase = "https://air-quality-api.open-meteo.com/v1/air-quality"

    func report(for place: GeoPlace) async throws -> AirQualityReport {
        if place.isInSingapore, let psi = try? await singaporePSI(near: place.coordinate) {
            return psi
        }
        return try await usAQI(for: place)
    }

    /// NEA's 24-hour PSI for the region nearest `coordinate`, plus every region's reading.
    func singaporePSI(near coordinate: CLLocationCoordinate2D) async throws -> AirQualityReport {
        let (data, response) = try await session.data(from: psiURL)
        try Self.validate(response)
        let decoded = try JSONDecoder().decode(PSIResponse.self, from: data)
        guard let item = decoded.data.items.first,
              let psi = item.readings["psi_twenty_four_hourly"] else { throw WeatherError.badResponse }

        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let nearest = decoded.data.regionMetadata
            .filter { psi[$0.name] != nil }
            .min { a, b in a.location.distance(from: here) < b.location.distance(from: here) }
        guard let region = nearest, let value = psi[region.name] else { throw WeatherError.badResponse }

        let order = ["north", "south", "east", "west", "central"]
        let regions = order.compactMap { name in
            psi[name].map { AirQualityReport.RegionReading(name: name.capitalized, value: Int($0)) }
        }
        return AirQualityReport(
            scale: .psi,
            value: Int(value),
            pm25: item.readings["pm25_twenty_four_hourly"]?[region.name],
            regionName: region.name.capitalized,
            regions: regions,
            updated: (item.updatedTimestamp ?? item.timestamp).flatMap(Self.parseISO))
    }

    func usAQI(for place: GeoPlace) async throws -> AirQualityReport {
        guard var comps = URLComponents(string: openMeteoBase) else { throw WeatherError.badResponse }
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "current", value: "us_aqi,pm2_5"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = comps.url else { throw WeatherError.badResponse }
        let (data, response) = try await session.data(from: url)
        try Self.validate(response)
        let current = try JSONDecoder().decode(OpenMeteoAirResponse.self, from: data).current
        guard let aqi = current.usAQI else { throw WeatherError.badResponse }
        return AirQualityReport(scale: .usAQI, value: Int(aqi.rounded()), pm25: current.pm25,
                                regionName: nil, regions: [], updated: nil)
    }

    private static func parseISO(_ s: String) -> Date? {
        ISO8601DateFormatter().date(from: s)
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw WeatherError.badResponse
        }
    }
}

// MARK: - Wire formats

/// data.gov.sg v2 real-time PSI.
private struct PSIResponse: Decodable {
    struct Payload: Decodable {
        let regionMetadata: [Region]
        let items: [Item]
    }
    struct Region: Decodable {
        let name: String
        let labelLocation: LatLon
        var location: CLLocation { CLLocation(latitude: labelLocation.latitude, longitude: labelLocation.longitude) }
    }
    struct LatLon: Decodable {
        let latitude: Double
        let longitude: Double
    }
    struct Item: Decodable {
        let timestamp: String?
        let updatedTimestamp: String?
        let readings: [String: [String: Double]]
    }
    let data: Payload
}

private struct OpenMeteoAirResponse: Decodable {
    struct Current: Decodable {
        let usAQI: Double?
        let pm25: Double?
        enum CodingKeys: String, CodingKey {
            case usAQI = "us_aqi"
            case pm25 = "pm2_5"
        }
    }
    let current: Current
}
