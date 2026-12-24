import CoreLocation
import Foundation

/// A place the rider chose to look for cars around, instead of where the phone is.
/// Kept on the phone until they change it or log out.
nonisolated struct SearchPlace: Codable, Equatable {
    let latitude: Double
    let longitude: Double
    /// "Split", for the location pill.
    let name: String

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

    private static let storageKey = "exploreSearchPlace"

    static var saved: SearchPlace? {
        get {
            UserDefaults.standard.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(SearchPlace.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
        }
    }
}
