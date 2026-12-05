import SwiftUI
import MapKit

// MARK: - Categories

/// What the Nearby tab can look for, mapped to Apple Maps point-of-interest categories.
enum NearbyCategory: String, CaseIterable, Identifiable {
    case eateries, attractions, stations

    var id: Self { self }

    var title: String {
        switch self {
        case .eateries:    return "Eateries"
        case .attractions: return "Attractions"
        case .stations:    return "Train stations"
        }
    }

    var symbol: String {
        switch self {
        case .eateries:    return "fork.knife"
        case .attractions: return "star.fill"
        case .stations:    return "tram.fill"
        }
    }

    var tint: Color {
        switch self {
        case .eateries:    return .orange
        case .attractions: return .purple
        case .stations:    return .blue
        }
    }

    /// Search radius in metres (stations are sparser, so look further).
    var radius: CLLocationDistance {
        self == .stations ? 3000 : 1500
    }

    var poiCategories: [MKPointOfInterestCategory] {
        switch self {
        case .eateries:
            return [.restaurant, .cafe, .bakery, .foodMarket, .brewery, .winery]
        case .attractions:
            return [.museum, .amusementPark, .aquarium, .zoo, .park, .nationalPark,
                    .beach, .theater, .stadium]
        case .stations:
            return [.publicTransport]
        }
    }
}

struct NearbyPlace: Identifiable {
    let id = UUID()
    let mapItem: MKMapItem
    let category: NearbyCategory
    let distance: CLLocationDistance

    var name: String { mapItem.name ?? "Unnamed place" }
    var coordinate: CLLocationCoordinate2D { mapItem.placemark.coordinate }
    var address: String? { mapItem.placemark.title }
}

// MARK: - View

/// Nearby tab: an Apple map centred on the user's current location, with nearby
/// eateries, tourist attractions or train stations as markers.
struct NearbyView: View {
    /// Shown when location is off or unavailable.
    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 1.2903, longitude: 103.8519) // Singapore

    @State private var position: MapCameraPosition = .automatic
    @State private var category: NearbyCategory = .eateries
    @State private var places: [NearbyPlace] = []
    @State private var selectedID: NearbyPlace.ID?
    @State private var searchCenter: CLLocationCoordinate2D?
    @State private var visibleCenter: CLLocationCoordinate2D?
    @State private var isLocating = false
    @State private var isSearching = false
    @State private var notice: String?

    private var selected: NearbyPlace? { places.first { $0.id == selectedID } }

    /// The user panned away from where the last search ran.
    private var showSearchHere: Bool {
        guard let searchCenter, let visibleCenter, !isSearching else { return false }
        let moved = CLLocation(latitude: searchCenter.latitude, longitude: searchCenter.longitude)
            .distance(from: CLLocation(latitude: visibleCenter.latitude, longitude: visibleCenter.longitude))
        return moved > category.radius * 0.5
    }

    var body: some View {
        NavigationStack {
            Map(position: $position, selection: $selectedID) {
                UserAnnotation()
                ForEach(places) { place in
                    Marker(place.name, systemImage: place.category.symbol, coordinate: place.coordinate)
                        .tint(place.category.tint)
                        .tag(place.id)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleCenter = context.region.center
            }
            .safeAreaInset(edge: .top) { topBar }
            .safeAreaInset(edge: .bottom) { bottomPanel }
            .navigationTitle("Nearby")
            .navigationBarTitleDisplayMode(.inline)
            .task { await locateAndSearch() }
            .onChange(of: category) {
                selectedID = nil
                Task { await search(around: searchCenter ?? Self.fallbackCenter, recenter: true) }
            }
        }
    }

    // MARK: Top: categories, locate me, search this area

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("Category", selection: $category) {
                    ForEach(NearbyCategory.allCases) { c in
                        Label(c.title, systemImage: c.symbol).tag(c)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    Task { await locateAndSearch() }
                } label: {
                    Group {
                        if isLocating { ProgressView() } else { Image(systemName: "location.fill") }
                    }
                    .frame(width: 44, height: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Use my current location")
            }

            if showSearchHere, let visibleCenter {
                Button {
                    Task { await search(around: visibleCenter, recenter: false) }
                } label: {
                    Label("Search this area", systemImage: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: Bottom: selected place, or a scrollable strip of results

    @ViewBuilder
    private var bottomPanel: some View {
        if let selected {
            PlaceCard(place: selected) { selectedID = nil }
                .padding()
        } else if isSearching {
            statusPill { ProgressView(); Text("Finding \(category.title.lowercased())…") }
        } else if let notice {
            statusPill { Image(systemName: "info.circle"); Text(notice) }
        } else if !places.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(places) { place in
                        Button {
                            selectedID = place.id
                            withAnimation {
                                position = .region(MKCoordinateRegion(center: place.coordinate,
                                                                      latitudinalMeters: 600,
                                                                      longitudinalMeters: 600))
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(place.name, systemImage: place.category.symbol)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(distanceText(place.distance))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 180, alignment: .leading)
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 10)
        }
    }

    private func statusPill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8, content: content)
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding(.bottom, 10)
    }

    // MARK: Location + search

    /// Detects the current location, centres the map on it and searches around it.
    private func locateAndSearch() async {
        isLocating = true
        defer { isLocating = false }
        let center: CLLocationCoordinate2D
        do {
            center = try await LocationProvider().currentLocation().coordinate
            notice = nil
        } catch {
            center = searchCenter ?? Self.fallbackCenter
            notice = (error as? LocalizedError)?.errorDescription
        }
        let keepNotice = notice
        await search(around: center, recenter: true)
        if keepNotice != nil { notice = keepNotice }
    }

    private func search(around center: CLLocationCoordinate2D, recenter: Bool) async {
        let category = self.category
        isSearching = true
        notice = nil
        searchCenter = center
        if recenter {
            withAnimation {
                position = .region(MKCoordinateRegion(center: center,
                                                      latitudinalMeters: category.radius * 2.2,
                                                      longitudinalMeters: category.radius * 2.2))
            }
            visibleCenter = center
        }

        var items: [MKMapItem] = []
        do {
            if category == .stations {
                // Rail stations specifically, not every bus stop.
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = "train station"
                request.resultTypes = .pointOfInterest
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: category.poiCategories)
                request.region = MKCoordinateRegion(center: center,
                                                    latitudinalMeters: category.radius * 2,
                                                    longitudinalMeters: category.radius * 2)
                items = try await MKLocalSearch(request: request).start().mapItems
            } else {
                let request = MKLocalPointsOfInterestRequest(center: center, radius: category.radius)
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: category.poiCategories)
                items = try await MKLocalSearch(request: request).start().mapItems
            }
        } catch {
            items = []
        }

        // The user may have switched category while this ran.
        guard category == self.category else { return }
        let origin = CLLocation(latitude: center.latitude, longitude: center.longitude)
        places = items
            .map { item in
                let c = item.placemark.coordinate
                return NearbyPlace(mapItem: item, category: category,
                                   distance: origin.distance(from: CLLocation(latitude: c.latitude,
                                                                              longitude: c.longitude)))
            }
            .filter { $0.distance <= category.radius * 1.5 }
            .sorted { $0.distance < $1.distance }
        isSearching = false
        // Frame the results (they often sit within a few hundred metres).
        if recenter, let farthest = places.map(\.distance).max() {
            let span = min(max(farthest * 2.6, 700), category.radius * 2.2)
            withAnimation {
                position = .region(MKCoordinateRegion(center: center,
                                                      latitudinalMeters: span,
                                                      longitudinalMeters: span))
            }
        }
        if places.isEmpty {
            notice = "No \(category.title.lowercased()) found nearby."
        }
    }

    private func distanceText(_ metres: CLLocationDistance) -> String {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        return formatter.string(fromDistance: metres) + " away"
    }
}

// MARK: - Selected place card

private struct PlaceCard: View {
    let place: NearbyPlace
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: place.category.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(place.category.tint, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
            }
            if let address = place.address {
                Text(address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack {
                Button {
                    place.mapItem.openInMaps(launchOptions: [
                        MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking,
                    ])
                } label: {
                    Label("Directions", systemImage: "figure.walk")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if let url = place.mapItem.url {
                    Link(destination: url) {
                        Label("Website", systemImage: "safari").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var subtitle: String {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        return "\(place.category.title) · \(formatter.string(fromDistance: place.distance)) away"
    }
}

#Preview { NearbyView() }
