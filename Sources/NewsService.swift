import Foundation
import CoreLocation

// MARK: - Models

/// A weather-related headline from a publisher RSS feed. Tapping opens the article.
struct NewsArticle: Identifiable, Hashable {
    let title: String
    let summary: String?
    let link: URL
    let source: String
    let published: Date?
    var id: URL { link }
}

/// An official alert: a PUB flood alert in Singapore, or a GDACS disaster event nearby.
struct HazardAlert: Identifiable {
    enum Kind {
        case flood, cyclone, drought, wildfire, other

        var symbol: String {
            switch self {
            case .flood:    return "water.waves"
            case .cyclone:  return "hurricane"
            case .drought:  return "sun.max.trianglebadge.exclamationmark"
            case .wildfire: return "flame.fill"
            case .other:    return "exclamationmark.triangle.fill"
            }
        }
    }

    enum Level: Int, Comparable {
        case info = 0, green, orange, red
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String?
    let level: Level
    let issued: Date?
    let url: URL?
    let source: String
    let distanceKm: Double?
}

// MARK: - Service

/// Local weather news and alerts:
/// - Headlines: CNA + The Straits Times RSS (Singapore & Asia), filtered to weather topics.
/// - Flood alerts: PUB via data.gov.sg (Singapore).
/// - Severe events: GDACS (UN/EC Global Disaster Alert and Coordination System) — floods,
///   tropical cyclones, droughts and wildfires near the user.
struct NewsService {
    private let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    private static let feeds: [(source: String, url: String)] = [
        ("CNA", "https://www.channelnewsasia.com/api/v1/rss-outbound-feed?_format=xml&category=10416"),
        ("CNA", "https://www.channelnewsasia.com/api/v1/rss-outbound-feed?_format=xml"),
        ("The Straits Times", "https://www.straitstimes.com/news/singapore/rss.xml"),
        ("The Straits Times", "https://www.straitstimes.com/news/asia/rss.xml"),
    ]

    /// Whole-word weather topics; matched case-insensitively against title + summary.
    private static let weatherTopics = try! NSRegularExpression(
        pattern: #"\b(floods?|flooding|flooded|flash floods?|haze|hazy|psi|air quality|rain|rains|rainy|rainfall|raining|downpours?|showers|storms?|stormy|thunderstorms?|thundery|lightning|weather|monsoon|heatwaves?|heat stress|temperatures?|typhoons?|cyclones?|hurricanes?|landslides?|droughts?|wildfires?|forest fires?|strong winds|el ni[nñ]o|la ni[nñ]a|meteorological)\b"#,
        options: [.caseInsensitive])

    // MARK: Headlines

    func weatherNews(limit: Int = 30) async -> [NewsArticle] {
        let all = await withTaskGroup(of: [NewsArticle].self) { group in
            for feed in Self.feeds {
                group.addTask { (try? await fetchFeed(feed.url, source: feed.source)) ?? [] }
            }
            return await group.reduce(into: [NewsArticle]()) { $0 += $1 }
        }
        var seen = Set<String>()
        return all
            .filter { Self.isWeatherRelated($0) }
            .filter { seen.insert($0.link.absoluteString).inserted && seen.insert(Self.key($0.title)).inserted }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            .prefix(limit)
            .map { $0 }
    }

    private func fetchFeed(_ urlString: String, source: String) async throws -> [NewsArticle] {
        guard let url = URL(string: urlString) else { return [] }
        let (data, response) = try await session.data(from: url)
        try Self.validate(response)
        return RSSParser.parse(data).compactMap { item in
            guard let link = URL(string: item.link.trimmingCharacters(in: .whitespacesAndNewlines)),
                  !item.title.isEmpty else { return nil }
            return NewsArticle(title: item.title, summary: item.summary, link: link,
                               source: source, published: item.published)
        }
    }

    private static func isWeatherRelated(_ a: NewsArticle) -> Bool {
        let text = a.title + " " + (a.summary ?? "")
        let range = NSRange(text.startIndex..., in: text)
        return weatherTopics.firstMatch(in: text, range: range) != nil
    }

    private static func key(_ title: String) -> String {
        title.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    // MARK: Alerts

    /// PUB flood alerts currently in effect (data.gov.sg, refreshed every 2 minutes).
    /// The feed's reading fields aren't formally documented, so they're read leniently.
    func singaporeFloodAlerts() async throws -> [HazardAlert] {
        let url = URL(string: "https://api-open.data.gov.sg/v2/real-time/api/weather/flood-alerts")!
        let (data, response) = try await session.data(from: url)
        try Self.validate(response)
        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        guard let latest = root["data"]?["records"]?.array?.first,
              let readings = latest["item"]?["readings"]?.array else { return [] }
        let issued = latest["datetime"]?.string.flatMap { ISO8601DateFormatter().date(from: $0) }

        return readings.enumerated().map { index, reading in
            let title = reading.firstString(for: ["headline", "event", "title", "name"]) ?? "Flood alert"
            let area = reading.firstString(for: ["areaDesc", "area", "location", "locationName", "region"])
            let detail = reading.firstString(for: ["description", "instruction", "message", "text"])
            let severity = reading.firstString(for: ["severity", "level"])?.lowercased() ?? ""
            let level: HazardAlert.Level =
                severity.contains("extreme") || severity.contains("severe") || severity.contains("high") ? .red : .orange
            return HazardAlert(
                id: "pub-\(index)-\(title)",
                kind: .flood,
                title: area.map { "\(title) — \($0)" } ?? title,
                detail: detail,
                level: level,
                issued: reading.firstString(for: ["effective", "sent", "datetime", "timestamp"])
                    .flatMap { ISO8601DateFormatter().date(from: $0) } ?? issued,
                url: URL(string: "https://www.pub.gov.sg"),
                source: "PUB",
                distanceKm: nil)
        }
    }

    /// Weather-related GDACS events from the last two weeks within `radiusKm` of the user,
    /// or affecting the user's country.
    func disasterAlerts(near coordinate: CLLocationCoordinate2D, countryCode: String?,
                        radiusKm: Double = 2500) async throws -> [HazardAlert] {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "UTC")
        day.dateFormat = "yyyy-MM-dd"
        let now = Date()
        var comps = URLComponents(string: "https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH")!
        comps.queryItems = [
            URLQueryItem(name: "eventlist", value: "FL;TC;DR;WF"),
            URLQueryItem(name: "fromDate", value: day.string(from: now.addingTimeInterval(-14 * 86_400))),
            URLQueryItem(name: "toDate", value: day.string(from: now)),
            URLQueryItem(name: "alertlevel", value: "green;orange;red"),
        ]
        let (data, response) = try await session.data(from: comps.url!)
        try Self.validate(response)
        guard !data.isEmpty else { return [] }   // 204: no events in the window

        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let events = try JSONDecoder().decode(GDACSResponse.self, from: data).features
        let iso2 = countryCode?.uppercased()

        return events.compactMap { event -> HazardAlert? in
            let p = event.properties
            guard p.iscurrent?.lowercased() != "false" else { return nil }
            let coords = event.geometry.coordinates
            var distance: Double?
            if coords.count >= 2 {
                distance = CLLocation(latitude: coords[1], longitude: coords[0]).distance(from: here) / 1000
            }
            let inCountry = iso2 != nil && (p.affectedcountries ?? []).contains { $0.iso2?.uppercased() == iso2 }
            guard inCountry || (distance ?? .infinity) <= radiusKm else { return nil }

            let kind: HazardAlert.Kind = switch p.eventtype {
                case "FL": .flood
                case "TC": .cyclone
                case "DR": .drought
                case "WF": .wildfire
                default:   .other
            }
            let level: HazardAlert.Level = switch p.alertlevel.lowercased() {
                case "red":    .red
                case "orange": .orange
                default:       .green
            }
            return HazardAlert(
                id: "gdacs-\(p.eventtype)-\(p.eventid)",
                kind: kind,
                title: p.name ?? p.eventtype,
                // GDACS reports floods as "Magnitude 0" — not worth showing.
                detail: p.severitydata?.severitytext.flatMap { $0.hasPrefix("Magnitude 0") ? nil : $0 },
                level: level,
                issued: p.fromdate.flatMap(Self.parseGDACSDate),
                url: p.url?.report.flatMap(URL.init(string:)),
                source: "GDACS",
                distanceKm: distance)
        }
        .sorted { a, b in
            a.level != b.level ? a.level > b.level : (a.distanceKm ?? .infinity) < (b.distanceKm ?? .infinity)
        }
        .collapsingMinorDuplicates()
    }

    private static func parseGDACSDate(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: s)
    }

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw WeatherError.badResponse
        }
    }
}

private extension Array where Element == HazardAlert {
    /// GDACS lists every fire cluster / flood polygon as its own event, so a single haze
    /// episode can be 20+ "Forest fires in Indonesia" rows. Merge green-level events with
    /// the same title into the nearest one ("12 active · nearest 478 km"); orange and red
    /// events always stay individual. Input must already be sorted nearest-first per level.
    func collapsingMinorDuplicates() -> [HazardAlert] {
        var counts: [String: Int] = [:]
        for alert in self where alert.level == .green { counts[alert.title, default: 0] += 1 }
        var emitted = Set<String>()
        return compactMap { alert in
            guard alert.level == .green, let count = counts[alert.title], count > 1 else { return alert }
            guard emitted.insert(alert.title).inserted else { return nil }
            let nearest = alert.distanceKm.map { " · nearest \(Int($0.rounded()).formatted()) km away" } ?? ""
            return HazardAlert(id: alert.id, kind: alert.kind, title: alert.title,
                               detail: "\(count) active events\(nearest)", level: alert.level,
                               issued: alert.issued, url: alert.url, source: alert.source,
                               distanceKm: nil)
        }
    }
}

// MARK: - GDACS wire format

private struct GDACSResponse: Decodable {
    struct Feature: Decodable {
        let geometry: Geometry
        let properties: Properties
    }
    struct Geometry: Decodable {
        let coordinates: [Double]   // [lon, lat] for the event's centroid point
    }
    struct Properties: Decodable {
        let eventtype: String
        let eventid: Int
        let name: String?
        let alertlevel: String
        let iscurrent: String?
        let fromdate: String?
        let url: Links?
        let affectedcountries: [Country]?
        let severitydata: Severity?
    }
    struct Links: Decodable { let report: String? }
    struct Country: Decodable { let iso2: String? }
    struct Severity: Decodable { let severitytext: String? }
    let features: [Feature]
}

// MARK: - RSS

/// Minimal RSS 2.0 reader: title, link, description (HTML stripped) and pubDate per item.
enum RSSParser {
    struct Item {
        var title = ""
        var link = ""
        var summary: String?
        var published: Date?
    }

    static func parse(_ data: Data) -> [Item] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var items: [Item] = []
        private var current: Item?
        private var text = ""

        private static let dateFormatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            return f
        }()

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "item" { current = Item() }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            text += String(data: block, encoding: .utf8) ?? ""
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                    qualifiedName: String?) {
            guard current != nil else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title":       current?.title = value
            case "link":        current?.link = value
            case "description": current?.summary = Self.plainText(value)
            case "pubDate":     current?.published = Self.dateFormatter.date(from: value)
            case "item":
                if let item = current { items.append(item) }
                current = nil
            default: break
            }
            text = ""
        }

        /// Strip HTML tags and collapse whitespace; nil if nothing is left.
        private static func plainText(_ html: String) -> String? {
            let stripped = html
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "\\\"", with: "\"")   // feeds sometimes ship \" escapes
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return stripped.isEmpty ? nil : stripped
        }
    }
}

// MARK: - Lenient JSON

/// Untyped JSON, for feeds whose schema isn't documented.
enum JSONValue: Decodable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    subscript(key: String) -> JSONValue? {
        if case let .object(o) = self { return o[key] }
        return nil
    }

    var array: [JSONValue]? {
        if case let .array(a) = self { return a }
        return nil
    }

    var string: String? {
        if case let .string(s) = self, !s.trimmingCharacters(in: .whitespaces).isEmpty { return s }
        return nil
    }

    /// First non-empty string under any of `keys`, searching nested objects/arrays breadth-first.
    func firstString(for keys: [String]) -> String? {
        var queue: [JSONValue] = [self]
        while !queue.isEmpty {
            let node = queue.removeFirst()
            switch node {
            case .object(let o):
                for key in keys {
                    if let s = o[key]?.string { return s }
                }
                queue += o.values
            case .array(let a):
                queue += a
            default:
                break
            }
        }
        return nil
    }
}
