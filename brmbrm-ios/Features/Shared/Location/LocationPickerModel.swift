import CoreLocation
import MapKit
import Observation
import SwiftUI

/// A spot on the map plus its address in words.
nonisolated struct PickedLocation: Hashable {
    let latitude: Double
    let longitude: Double
    let address: String?

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// A circle the picked spot should stay inside, e.g. how far the driver picks riders up.
nonisolated struct PickerArea: Hashable {
    let latitude: Double
    let longitude: Double
    let radiusKm: Int

    var center: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) <= Double(radiusKm) * 1000
    }
}

/// The map picker's state: where the pin is, its address, and place search.
@MainActor
@Observable
final class LocationPickerModel: NSObject {
    var camera: MapCameraPosition
    private(set) var center: CLLocationCoordinate2D
    private(set) var address: String?
    private(set) var isResolvingAddress = false

    var query = "" {
        didSet { query.isEmpty ? (suggestions = []) : (completer.queryFragment = query) }
    }
    private(set) var suggestions: [MKLocalSearchCompletion] = []

    let area: PickerArea?
    private let completer = MKLocalSearchCompleter()
    private var geocodeTask: Task<Void, Never>?

    init(initial: PickedLocation?, area: PickerArea?) {
        self.area = area
        let start = initial?.coordinate ?? area?.center ?? CLLocationCoordinate2D(latitude: 45.8131, longitude: 15.9775) // Zagreb
        center = start
        address = initial?.address
        camera = .region(MKCoordinateRegion(center: start, latitudinalMeters: 2500, longitudinalMeters: 2500))
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        completer.region = MKCoordinateRegion(center: start, latitudinalMeters: 100_000, longitudinalMeters: 100_000)
    }

    /// False when the pin is outside the area (the backend has the final word).
    var isInsideArea: Bool { area?.contains(center) ?? true }

    var picked: PickedLocation { PickedLocation(latitude: center.latitude, longitude: center.longitude, address: address) }

    /// Starts at the user's location when nothing was picked before.
    func centerOnUser() async {
        if case let .found(coordinate) = await LocationProvider.currentLocation() {
            move(to: coordinate)
        }
    }

    /// The map stopped moving: the pin (fixed in the middle of the screen) is at the new center.
    func mapMoved(to coordinate: CLLocationCoordinate2D) {
        center = coordinate
        geocodeTask?.cancel()
        isResolvingAddress = true
        geocodeTask = Task {
            let place = await LocationProvider.place(at: coordinate)
            guard !Task.isCancelled else { return }
            address = place?.address ?? place?.city
            isResolvingAddress = false
        }
    }

    func select(_ suggestion: MKLocalSearchCompletion) async {
        query = ""
        suggestions = []
        guard let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion)).start().mapItems.first else { return }
        move(to: item.location.coordinate)
        geocodeTask?.cancel()
        isResolvingAddress = false
        address = [suggestion.title, suggestion.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func move(to coordinate: CLLocationCoordinate2D) {
        camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200))
        mapMoved(to: coordinate)
    }
}

extension LocationPickerModel: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = Array(completer.results.prefix(6))
        Task { @MainActor in self.suggestions = results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.suggestions = [] }
    }
}
