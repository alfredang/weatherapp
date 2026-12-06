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
            var list: [MKPointOfInterestCategory] = [.museum, .amusementPark, .aquarium, .zoo, .park,
                                                    .nationalPark, .beach, .theater, .stadium]
            if #available(iOS 18.0, *) {
                list += [.landmark, .nationalMonument, .castle, .fortress, .musicVenue]
            }
            return list
        case .stations:
            return [.publicTransport]
        }
    }
}

/// Map look: the street map, or satellite imagery ("Earth view") with the
/// road and street names drawn on top.
enum NearbyMapMode: String, CaseIterable, Identifiable {
    case streets, earth

    var id: Self { self }
    var title: String { self == .streets ? "Map" : "Earth" }
    var symbol: String { self == .streets ? "map" : "globe.asia.australia.fill" }

    var style: MapStyle {
        switch self {
        case .streets:
            return .standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .earth:
            return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: false)
        }
    }
}

/// A Street View (Look Around) scene ready to show, with what it is of.
struct LookAroundTarget: Identifiable {
    let id = UUID()
    let title: String
    let scene: MKLookAroundScene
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

/// Nearby tab: an Apple map centred on the user's GPS location at street level,
/// with nearby eateries, tourist attractions or train stations as markers. The
/// map can switch to satellite imagery (Earth view) and open Apple's Look Around
/// street-level imagery (Street View) for the selected place or where you are.
struct NearbyView: View {
    /// Shown when location is off or unavailable.
    private static let fallbackCenter = CLLocationCoordinate2D(latitude: 1.2903, longitude: 103.8519) // Singapore
    /// Street-level view: about 700 m across, so street and road names show.
    private static let streetSpan: CLLocationDistance = 700

    @State private var position: MapCameraPosition = .automatic
    @State private var category: NearbyCategory = .eateries
    @State private var places: [NearbyPlace] = []
    @State private var selectedID: NearbyPlace.ID?
    @State private var searchCenter: CLLocationCoordinate2D?
    @State private var visibleCenter: CLLocationCoordinate2D?
    @State private var isLocating = false
    @State private var isSearching = false
    @State private var notice: String?
    @State private var mapMode: NearbyMapMode = .streets
    @State private var lookAround: LookAroundTarget?
    @State private var isLoadingLookAround = false
    @State private var alertMessage: String?
    /// Travel mode: the city / area / address typed in the search box. nil = around me.
    @State private var placeQuery = ""
    @State private var exploring: String?
    @State private var isFindingPlace = false
    @FocusState private var searchFocused: Bool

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
            .mapStyle(mapMode.style)
            .mapControls {
                MapCompass()
                MapScaleView()
                MapPitchToggle()
            }
            .overlay(alignment: .topTrailing) { mapButtons }
            // A sheet built from a scene that already exists. The built-in
            // lookAroundViewer read its scene before the request finished and
            // opened nothing (v1.6 build 12 on device).
            .sheet(item: $lookAround) { target in
                LookAroundSheet(target: target)
            }
            .alert("Street View", isPresented: Binding(get: { alertMessage != nil },
                                                       set: { if !$0 { alertMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleCenter = context.region.center
            }
            .safeAreaInset(edge: .top) { topBar }
            .safeAreaInset(edge: .bottom) { bottomPanel }
            .navigationTitle("Nearby")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await locateAndSearch()
                #if DEBUG
                // Screenshot / QA hooks: `-nearbyQuery Tokyo` searches a place,
                // `-nearbyStreetView 1` opens Street View for the nearest result.
                let defaults = UserDefaults.standard
                if let q = defaults.string(forKey: "nearbyQuery"), !q.isEmpty {
                    placeQuery = q
                    await findPlace()
                }
                if defaults.bool(forKey: "nearbyStreetView"), let first = places.first {
                    selectedID = first.id
                    await openLookAround(for: first)
                }
                #endif
            }
            .onChange(of: category) {
                selectedID = nil
                Task { await search(around: searchCenter ?? Self.fallbackCenter, recenter: true) }
            }
        }
    }

    // MARK: Top: categories, locate me, search this area

    private var topBar: some View {
        VStack(spacing: 8) {
            placeSearchField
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

    /// Travel mode: search a city, area, hotel or address anywhere in the world and
    /// look for eateries, attractions and stations around it.
    private var placeSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.subtext)
            TextField("Search a city, area or address", text: $placeQuery)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { Task { await findPlace() } }
            if isFindingPlace {
                ProgressView()
            } else if !placeQuery.isEmpty || exploring != nil {
                Button {
                    placeQuery = ""
                    searchFocused = false
                    if exploring != nil { Task { await locateAndSearch() } }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.subtext)
                }
                .accessibilityLabel("Clear search and go back to my location")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(Theme.subtext.opacity(0.25), lineWidth: 1))
    }

    /// Finds the typed place, moves the map there and searches the category around it.
    private func findPlace() async {
        let query = placeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchFocused = false
        isFindingPlace = true
        defer { isFindingPlace = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else {
            notice = "Couldn't find \"\(query)\". Try a city, area or full address."
            return
        }
        selectedID = nil
        exploring = item.name ?? query
        await search(around: item.placemark.coordinate, recenter: true)
    }

    // MARK: Map buttons: Earth view toggle, Street View

    private var mapButtons: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation { mapMode = mapMode == .streets ? .earth : .streets }
            } label: {
                Image(systemName: mapMode == .streets ? NearbyMapMode.earth.symbol : NearbyMapMode.streets.symbol)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(mapMode == .streets ? "Show Earth view" : "Show street map")

            Divider().frame(width: 44)

            Button {
                Task { await openLookAround(for: selected) }
            } label: {
                Group {
                    if isLoadingLookAround { ProgressView() } else { Image(systemName: "binoculars.fill") }
                }
                .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Street View")
        }
        .font(.title3)
        .foregroundStyle(Theme.accent)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        .padding(.trailing, 10)
        .padding(.top, 10)
    }

    /// Street View: Apple's Look Around imagery for a place, or else the map
    /// centre. A shop's pin often sits inside a building, so when there is no
    /// scene at the exact spot it tries the nearest street within ~100 m.
    private func openLookAround(for place: NearbyPlace?) async {
        let coordinate = place?.coordinate ?? visibleCenter ?? searchCenter ?? Self.fallbackCenter
        isLoadingLookAround = true
        defer { isLoadingLookAround = false }

        var scene: MKLookAroundScene?
        if let place {
            scene = try? await MKLookAroundSceneRequest(mapItem: place.mapItem).scene
        }
        if scene == nil {
            scene = try? await MKLookAroundSceneRequest(coordinate: coordinate).scene
        }
        if scene == nil {
            scene = await nearestScene(around: coordinate)
        }
        if let scene {
            lookAround = LookAroundTarget(title: place?.name ?? exploring ?? "Street View", scene: scene)
        } else {
            alertMessage = "Apple has no Street View imagery near this spot yet. Try a place on a main road."
        }
    }

    /// The first scene found on rings 40 m and 90 m around a point.
    private func nearestScene(around c: CLLocationCoordinate2D) async -> MKLookAroundScene? {
        for radius in [40.0, 90.0] {
            let points = (0..<8).map { k -> CLLocationCoordinate2D in
                let angle = Double(k) * .pi / 4
                return CLLocationCoordinate2D(
                    latitude: c.latitude + radius * cos(angle) / 111_320,
                    longitude: c.longitude + radius * sin(angle) / (111_320 * cos(c.latitude * .pi / 180)))
            }
            let found = await withTaskGroup(of: MKLookAroundScene?.self) { group in
                for p in points {
                    group.addTask { try? await MKLookAroundSceneRequest(coordinate: p).scene }
                }
                for await scene in group where scene != nil {
                    group.cancelAll()
                    return scene
                }
                return nil
            }
            if let found { return found }
        }
        return nil
    }

    // MARK: Bottom: selected place, or a scrollable strip of results

    @ViewBuilder
    private var bottomPanel: some View {
        if let selected {
            PlaceCard(place: selected,
                      distanceLabel: distanceText(selected.distance),
                      onStreetView: { Task { await openLookAround(for: selected) } },
                      onClose: { selectedID = nil })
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
                                    .foregroundStyle(Theme.subtext)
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
        exploring = nil
        placeQuery = ""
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
                                                      latitudinalMeters: Self.streetSpan,
                                                      longitudinalMeters: Self.streetSpan))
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
        // Stay at street level on your location; zoom out only as far as needed
        // to show the nearest result (e.g. a train station 1.5 km away).
        if recenter, let nearest = places.first?.distance, nearest * 2.4 > Self.streetSpan {
            let span = min(nearest * 2.4, category.radius * 2.2)
            withAnimation {
                position = .region(MKCoordinateRegion(center: center,
                                                      latitudinalMeters: span,
                                                      longitudinalMeters: span))
            }
        }
        if places.isEmpty {
            notice = "No \(category.title.lowercased()) found \(exploring.map { "near \($0)" } ?? "nearby")."
        }
    }

    private func distanceText(_ metres: CLLocationDistance) -> String {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        let d = formatter.string(fromDistance: metres)
        if let exploring { return "\(d) from \(exploring)" }
        return d + " away"
    }
}

// MARK: - Selected place card

private struct PlaceCard: View {
    let place: NearbyPlace
    let distanceLabel: String
    let onStreetView: () -> Void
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
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.subtext)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.subtext)
                }
                .accessibilityLabel("Close")
            }
            if let address = place.address {
                Text(address).font(.caption).foregroundStyle(Theme.subtext).lineLimit(2)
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
                Button(action: onStreetView) {
                    Label("Street View", systemImage: "binoculars.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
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

    private var subtitle: String { "\(place.category.title) · \(distanceLabel)" }
}

// MARK: - Street View sheet

/// Full-height Look Around: drag to look around, tap the arrows to move along the street.
private struct LookAroundSheet: View {
    let target: LookAroundTarget
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LookAroundPreview(initialScene: target.scene, allowsNavigation: true,
                              showsRoadLabels: true, pointsOfInterest: .all)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(target.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .presentationDragIndicator(.visible)
    }
}

#Preview { NearbyView() }
