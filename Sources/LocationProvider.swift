import Foundation
import CoreLocation

enum LocationError: LocalizedError {
    case denied
    case unavailable

    var errorDescription: String? {
        switch self {
        case .denied:
            return "Location access is off. Allow it in Settings → Privacy & Security → Location Services."
        case .unavailable:
            return "We couldn't determine your location. Try again, or search for a place instead."
        }
    }
}

/// One-shot async GPS fix around `CLLocationManager` for "use my current location".
/// Create it on the main thread (delegate callbacks then arrive on the main run loop).
///
/// It asks for the best (GPS) accuracy and keeps listening until a fresh fix is
/// accurate to `goodAccuracy` metres, or `timeout` seconds pass (then the best fix
/// seen so far is used). Cached fixes older than `maxAge` are ignored, so a stale
/// cell-tower position from another place is never returned.
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var best: CLLocation?
    private var timeoutTask: Task<Void, Never>?

    private let goodAccuracy: CLLocationAccuracy = 50   // metres
    private let maxAge: TimeInterval = 15               // seconds
    private let timeout: TimeInterval = 10              // seconds

    /// Purpose key in Info.plist → NSLocationTemporaryUsageDescriptionDictionary.
    private static let fullAccuracyPurpose = "PreciseNearby"

    func currentLocation() async throws -> CLLocation {
        // A second call while one is running: finish the first one cleanly.
        finish(with: .failure(LocationError.unavailable))

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .other

        switch manager.authorizationStatus {
        case .denied, .restricted:
            throw LocationError.denied
        default:
            break
        }

        return try await withCheckedThrowingContinuation { cont in
            continuation = cont
            best = nil
            if manager.authorizationStatus == .notDetermined {
                manager.requestWhenInUseAuthorization()   // start() follows in the callback
            } else {
                start()
            }
        }
    }

    private func start() {
        // "Approximate location" only gives a fix to within a few km — ask for
        // precise location for this session.
        if manager.accuracyAuthorization == .reducedAccuracy {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.fullAccuracyPurpose)
        }
        manager.startUpdatingLocation()
        timeoutTask?.cancel()
        timeoutTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.timeout))
            guard !Task.isCancelled, self.continuation != nil else { return }
            if let best = self.best {
                self.finish(with: .success(best))
            } else {
                self.finish(with: .failure(LocationError.unavailable))
            }
        }
    }

    private func finish(with result: Result<CLLocation, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        manager.stopUpdatingLocation()
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            start()
        case .denied, .restricted:
            finish(with: .failure(LocationError.denied))
        default:
            break   // .notDetermined — the permission prompt is still up
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard continuation != nil else { return }
        for location in locations {
            guard location.horizontalAccuracy >= 0,
                  abs(location.timestamp.timeIntervalSinceNow) <= maxAge else { continue }
            if best == nil || location.horizontalAccuracy < best!.horizontalAccuracy {
                best = location
            }
        }
        if let best, best.horizontalAccuracy <= goodAccuracy {
            finish(with: .success(best))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown is temporary: keep listening until the timeout.
        if (error as? CLError)?.code == .locationUnknown { return }
        if let best {
            finish(with: .success(best))
        } else {
            finish(with: .failure(LocationError.unavailable))
        }
    }
}
