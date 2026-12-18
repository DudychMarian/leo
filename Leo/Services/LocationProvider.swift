import CoreLocation

/// Finds the user's town once, so restaurant and chain foods can be matched to local menus.
/// Only the town name is kept and sent; never coordinates.
enum LocationProvider {
    enum LocationError: LocalizedError {
        case denied, unavailable

        var errorDescription: String? {
            switch self {
            case .denied: String(localized: "Allow location for Leo in Settings to use this.")
            case .unavailable: String(localized: "Leo couldn't find your location. Try again outdoors or later.")
            }
        }
    }

    /// e.g. "London, England".
    static func currentPlaceName() async throws -> String {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        var found: CLLocation?
        for try await update in CLLocationUpdate.liveUpdates() {
            if update.authorizationDenied || update.authorizationDeniedGlobally { throw LocationError.denied }
            if let location = update.location {
                found = location
                break
            }
        }
        guard let found else { throw LocationError.unavailable }
        let placemarks = try await CLGeocoder().reverseGeocodeLocation(found)
        guard let place = placemarks.first else { throw LocationError.unavailable }
        let parts = [place.locality, place.administrativeArea ?? place.country].compactMap { $0 }
        guard !parts.isEmpty else { throw LocationError.unavailable }
        return parts.joined(separator: ", ")
    }
}
