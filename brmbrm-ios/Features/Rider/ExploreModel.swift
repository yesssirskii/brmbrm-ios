import CoreLocation
import Foundation
import Observation

/// Loads nearby cars for the Explore screen and keeps them sorted.
@Observable
final class ExploreModel {
    enum SortOption: String, CaseIterable, Identifiable {
        case distance = "Distance"
        case popularity = "Popularity"
        case rating = "Rating"
        case price = "Price"

        var id: Self { self }

        var title: String {
            switch self {
            case .distance: t("explore.sort.distance")
            case .popularity: t("explore.sort.popularity")
            case .rating: t("explore.sort.rating")
            case .price: t("explore.sort.price")
            }
        }

        var systemImage: String {
            switch self {
            case .distance: "location"
            case .popularity: "star.fill"
            case .rating: "hand.thumbsup.fill"
            case .price: "eurosign"
            }
        }
    }

    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
        /// Location is off for BrmBrm; nothing to search around until it's turned on in Settings.
        case locationOff
        /// Allowed, but no fix this time.
        case locationUnavailable
    }

    static let radiusOptions = [10, 30, 50, 100]

    private(set) var cars: [NearbyCar] = []
    private(set) var state: LoadState = .idle
    /// The place the rider chose to search around. Nil: around the phone.
    private(set) var place = SearchPlace.saved
    private var phoneLocationName = t("explore.locating")
    private var phoneCoordinate: CLLocationCoordinate2D?
    private(set) var unreadMessages = 0
    var sort: SortOption = .distance {
        didSet { cars = sorted(cars) }
    }
    var radiusKm = 30

    private let carsService: CarsService
    private let chat: ChatService
    /// Where `phoneLocationName` was looked up, so small moves don't ask Apple Maps again.
    private var namedLocation: CLLocation?

    init(carsService: CarsService = CarsService(), chat: ChatService = ChatService()) {
        self.carsService = carsService
        self.chat = chat
    }

    var locationLabel: String { "\(place?.name ?? phoneLocationName), \(radiusKm) km" }

    /// Where the map for choosing a place opens: around the current search. Nil when there isn't one yet.
    var pickerStart: PickedLocation? {
        if let place { return PickedLocation(latitude: place.latitude, longitude: place.longitude, address: nil) }
        return phoneCoordinate.map { PickedLocation(latitude: $0.latitude, longitude: $0.longitude, address: nil) }
    }

    func search(around picked: PickedLocation) async {
        state = .loading
        let city = await LocationProvider.place(at: picked.coordinate)?.city
        let chosen = SearchPlace(latitude: picked.latitude, longitude: picked.longitude,
                                 name: city ?? picked.address ?? t("location_picker.unknown_address"))
        SearchPlace.saved = chosen
        place = chosen
        await load()
    }

    func searchAroundPhone() async {
        guard place != nil else { return }
        SearchPlace.saved = nil
        place = nil
        state = .loading
        await load()
    }

    func loadIfNeeded() async {
        if state == .idle { await load() }
    }

    func load() async {
        // Only on the very first load; during pull to refresh the swap cancelled the request (see RequestsModel).
        if state == .idle { state = .loading }
        await loadNearby()
        await loadUnreadCount()
    }

    private func loadNearby() async {
        // A chosen place needs no location permission, so don't ask for it.
        if let place {
            await loadCars(around: place.coordinate)
            return
        }
        let result = await LocationProvider.currentLocation()
        // The rider chose a place while we were waiting: that search has taken over.
        guard place == nil else { return }
        switch result {
        case .denied:
            cars = []
            phoneLocationName = t("explore.location_off_short")
            state = .locationOff
        case .unavailable:
            state = .locationUnavailable
        case let .found(coordinate):
            phoneCoordinate = coordinate
            await updateLocationName(for: coordinate)
            guard place == nil else { return }
            await loadCars(around: coordinate)
        }
    }

    private func loadCars(around coordinate: CLLocationCoordinate2D) async {
        let searched = place
        do {
            let found = try await carsService.nearby(coordinate, radiusKm: radiusKm)
            // Ignore the answer if the rider switched to another place meanwhile.
            guard place == searched else { return }
            cars = sorted(found)
            state = .loaded
        } catch {
            guard place == searched else { return }
            if error.isCancellation {
                if state == .loading { state = .idle }
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// "Samobor" for the pill, looked up again only after moving more than a kilometre.
    private func updateLocationName(for coordinate: CLLocationCoordinate2D) async {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if let namedLocation, namedLocation.distance(from: location) < 1_000 { return }
        phoneLocationName = await LocationProvider.place(at: coordinate)?.city ?? t("explore.near_you")
        namedLocation = location
    }

    func loadUnreadCount() async {
        if let count = try? await chat.unreadCount() {
            unreadMessages = count
        }
    }

    /// Sorting happens in the app for now (the backend always returns closest first).
    /// "Popularity" = most reviewed drivers, until we decide on a better definition.
    private func sorted(_ cars: [NearbyCar]) -> [NearbyCar] {
        switch sort {
        case .distance: cars.sorted { $0.distanceKm < $1.distanceKm }
        case .popularity: cars.sorted { $0.driver.ratingCount > $1.driver.ratingCount }
        case .rating: cars.sorted { $0.driver.ratingAverage > $1.driver.ratingAverage }
        case .price: cars.sorted { $0.car.pricePerHour < $1.car.pricePerHour }
        }
    }
}
