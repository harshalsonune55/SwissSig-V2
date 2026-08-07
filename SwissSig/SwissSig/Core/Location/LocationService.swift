import CoreLocation
import Combine
import Foundation

/// Resolves the reader's country so the feed can blend local headlines with
/// international ones. Only a country code ever leaves the device — the coordinate
/// itself is used once, in memory, and never stored or sent anywhere.
@MainActor
final class LocationService: NSObject, ObservableObject {
    enum Status: Equatable {
        case notDetermined
        case requesting
        case resolved(country: String)
        case denied
        /// Permission was granted but no usable country came back (airplane mode,
        /// simulator with no location set, geocoder failure).
        case unavailable
    }

    @Published private(set) var status: Status = .notDetermined

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private let store: UserDefaultsStore
    private var continuation: CheckedContinuation<String?, Never>?

    init(store: UserDefaultsStore) {
        self.store = store
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer

        if let saved = store.countryCode {
            status = .resolved(country: saved)
        } else if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            status = .denied
        }
    }

    var countryCode: String? { store.countryCode }

    /// Shows the system permission prompt if it hasn't been answered yet, then resolves
    /// the country. Returns the country code, or nil when unavailable for any reason.
    /// Safe to call more than once; a cached answer short-circuits the whole flow.
    @discardableResult
    func requestAccess() async -> String? {
        if let saved = store.countryCode {
            status = .resolved(country: saved)
            return saved
        }

        store.didRequestLocation = true
        status = .requesting

        switch manager.authorizationStatus {
        case .notDetermined:
            let granted = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                self.continuation = continuation
                manager.requestWhenInUseAuthorization()
            }
            return granted
        case .authorizedWhenInUse, .authorizedAlways:
            return await resolveCountry()
        default:
            status = .denied
            return nil
        }
    }

    private func resolveCountry() async -> String? {
        guard let location = await currentLocation() else {
            status = .unavailable
            return nil
        }

        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            guard let code = placemarks.first?.isoCountryCode?.lowercased(), !code.isEmpty else {
                status = .unavailable
                return nil
            }
            store.countryCode = code
            status = .resolved(country: code)
            return code
        } catch {
            status = .unavailable
            return nil
        }
    }

    /// A single fix. `requestLocation` delivers exactly one update (or one error), so
    /// the delegate callbacks below resume this continuation and nothing keeps running
    /// in the background afterwards.
    private func currentLocation() async -> CLLocation? {
        if let cached = manager.location {
            return cached
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<CLLocation?, Never>) in
            locationContinuation = continuation
            manager.requestLocation()
        }
    }

    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?

    private func finishAuthorization(with country: String?) {
        continuation?.resume(returning: country)
        continuation = nil
    }

    private func finishLocation(with location: CLLocation?) {
        locationContinuation?.resume(returning: location)
        locationContinuation = nil
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let authorization = manager.authorizationStatus
        Task { @MainActor in
            switch authorization {
            case .authorizedWhenInUse, .authorizedAlways:
                guard continuation != nil else { return }
                let country = await resolveCountry()
                finishAuthorization(with: country)
            case .denied, .restricted:
                status = .denied
                finishAuthorization(with: nil)
            case .notDetermined:
                break
            @unknown default:
                status = .unavailable
                finishAuthorization(with: nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in finishLocation(with: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finishLocation(with: nil) }
    }
}
