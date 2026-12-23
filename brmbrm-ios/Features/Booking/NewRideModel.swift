import CoreLocation
import Foundation
import Observation

/// Everything the "New ride" sheet needs: the ride type, the driver's schedule, free start times for the
/// picked day and duration, the meeting point (and destination), the price, and sending the request.
@Observable
final class NewRideModel {
    enum SlotsState: Equatable {
        case loading, loaded
        case failed(String)
        /// Destination ride without a price yet: the length of the ride (and so the free times) comes from the route.
        case needsRoute
    }

    enum QuoteState: Equatable {
        case idle, loading
        case failed(String)
    }

    /// What the free times depend on. The view reloads them whenever this changes (`.task(id:)`).
    struct SlotsQuery: Equatable {
        let day: Date
        let duration: Int?
        let type: RideType
    }

    static let durations = [30, 60, 90, 120, 180, 240]

    let car: NearbyCar
    /// The rider found the car around another place, so where the phone is now can't be the pickup.
    let needsPickupPin: Bool

    /// Days and times are shown in the driver's time zone, since that's where the ride happens.
    private(set) var timeZone: TimeZone = .current
    /// Weekdays the driver works (Calendar numbering, 1 = Sunday). Nil until the schedule has loaded.
    private(set) var workingWeekdays: Set<Int>?
    var selectedDay: Date
    var duration = 60

    private(set) var slots: [TimeSlot] = []
    private(set) var slotsState: SlotsState = .loading
    private(set) var price: Decimal?
    var selectedSlot: TimeSlot?

    var rideType: RideType = .joyride {
        didSet {
            guard rideType != oldValue else { return }
            selectedSlot = nil
            // Destination rides start at the rider's pin or at the driver's place.
            if rideType == .destination, !Self.destinationMeetingPoints.contains(meetingPoint) {
                meetingPoint = .riderComesToDriver
            }
        }
    }
    var meetingPoint: MeetingPointType = .riderComesToDriver
    /// The pin for "Pick me up" or "Agree on a spot".
    var meetingLocation: PickedLocation?
    var destination: PickedLocation?
    var note = ""

    private(set) var quote: RideQuote?
    private(set) var quoteState: QuoteState = .idle
    /// Hours before the start until which cancelling is free. The backend sends it; 12 until then.
    private(set) var freeCancellationHours = 12

    static let destinationMeetingPoints: [MeetingPointType] = [.driverComesToRider, .riderComesToDriver]

    private(set) var isSubmitting = false
    var errorMessage: String?
    private(set) var createdRide: Ride?

    private let cars: CarsService
    private let drivers: DriversService
    private let rides: RidesService

    init(car: NearbyCar, needsPickupPin: Bool = false, cars: CarsService = CarsService(), drivers: DriversService = DriversService(), rides: RidesService = RidesService()) {
        self.car = car
        self.needsPickupPin = needsPickupPin
        self.cars = cars
        self.drivers = drivers
        self.rides = rides
        selectedDay = Calendar.current.startOfDay(for: .now)
    }

    // MARK: Derived values

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Today plus the next 13 days.
    var days: [Date] {
        let today = calendar.startOfDay(for: .now)
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    var offersDestination: Bool { car.car.offersDestination }

    var meetingOptions: [MeetingPointType] {
        rideType == .destination ? Self.destinationMeetingPoints : MeetingPointType.allCases
    }

    /// How long the ride blocks the driver: picked for a joyride, from the route for a destination ride.
    var effectiveDuration: Int? { rideType == .joyride ? duration : quote?.durationMinutes }

    var slotsQuery: SlotsQuery { SlotsQuery(day: selectedDay, duration: effectiveDuration, type: rideType) }

    /// What the price depends on. Nil until there's enough to ask for one.
    var quoteRequest: RideQuoteRequest? {
        guard rideType == .destination, let destination else { return nil }
        let pickup = meetingPoint == .driverComesToRider ? meetingLocation : nil
        if meetingPoint == .driverComesToRider && pickup == nil { return nil }
        return RideQuoteRequest(carId: car.car.id, meetingPointType: meetingPoint,
                                pickupLatitude: pickup?.latitude, pickupLongitude: pickup?.longitude,
                                destinationLatitude: destination.latitude, destinationLongitude: destination.longitude)
    }

    /// Joyride: the exact price from the server once slots have loaded, an estimate before that.
    /// Destination ride: the quote's price (nil until it has loaded).
    var totalPrice: Decimal? {
        switch rideType {
        case .joyride: price ?? car.car.pricePerHour * Decimal(duration) / 60
        case .destination: quote?.price
        }
    }

    /// Free cancellation ends this long before the chosen start.
    var refundDeadline: Date? {
        selectedSlot.map { $0.startsAt.addingTimeInterval(-Double(freeCancellationHours) * 3600) }
    }

    /// Where the drawn route starts: the pickup pin, or the driver's rough area (their exact address stays hidden until confirmed).
    var routeStart: CLLocationCoordinate2D? {
        switch meetingPoint {
        case .driverComesToRider: meetingLocation?.coordinate
        default: CLLocationCoordinate2D(latitude: car.approximateLatitude, longitude: car.approximateLongitude)
        }
    }

    /// The circle "Pick me up" pins should stay inside: the driver's radius around the car's rough location.
    var pickupArea: PickerArea? {
        car.driver.serviceRadiusKm.map { PickerArea(latitude: car.approximateLatitude, longitude: car.approximateLongitude, radiusKm: $0) }
    }

    var canSubmit: Bool {
        guard selectedSlot != nil, totalPrice != nil, !isSubmitting else { return false }
        return rideType == .joyride || (quote != nil && destination != nil)
    }

    func isWorkingDay(_ day: Date) -> Bool {
        workingWeekdays?.contains(calendar.component(.weekday, from: day)) ?? true
    }

    func format(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return date.localized(style)
    }

    // MARK: Loading

    func loadSchedule() async {
        guard let schedule = try? await drivers.schedule(car.driver.id) else { return }
        if let zone = TimeZone(identifier: schedule.timeZoneId) {
            timeZone = zone
        }
        workingWeekdays = Set(schedule.windows.compactMap { Self.weekdayNumbers[$0.dayOfWeek] })

        // Start on the first day the driver actually works.
        let today = calendar.startOfDay(for: .now)
        selectedDay = days.first(where: isWorkingDay) ?? today
    }

    func loadSlots() async {
        guard let duration = effectiveDuration else {
            slots = []
            selectedSlot = nil
            slotsState = .needsRoute
            return
        }
        slotsState = .loading
        do {
            let response = try await cars.slots(carID: car.car.id, date: apiDate(selectedDay), durationMinutes: duration, type: rideType)
            slots = response.slots
            price = response.price
            if let hours = response.freeCancellationHours { freeCancellationHours = hours }
            slotsState = .loaded
            if let selectedSlot, !slots.contains(selectedSlot) {
                self.selectedSlot = nil
            }
        } catch {
            // Cancelled because the user picked another day/duration; the new load takes over.
            if Task.isCancelled { return }
            slotsState = .failed(error.localizedDescription)
        }
    }

    /// Asks the backend for the destination ride's distance and price. Called whenever the pins change.
    func loadQuote() async {
        guard let request = quoteRequest else {
            quote = nil
            quoteState = .idle
            return
        }
        quoteState = .loading
        do {
            let fresh = try await rides.quote(request)
            guard !Task.isCancelled else { return }
            if fresh.durationMinutes != quote?.durationMinutes { selectedSlot = nil }
            quote = fresh
            freeCancellationHours = fresh.freeCancellationHours
            quoteState = .idle
        } catch {
            if Task.isCancelled { return }
            quote = nil
            quoteState = .failed(error.localizedDescription)
        }
    }

    // MARK: Booking

    func requestRide() async {
        guard let slot = selectedSlot, let duration = effectiveDuration, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        var location = meetingPoint == .riderComesToDriver ? nil : meetingLocation
        if meetingPoint == .driverComesToRider && location == nil {
            if needsPickupPin {
                errorMessage = t("booking.new.error_pickup_pin")
                return
            }
            // No pin dropped: pick the rider up where they are now.
            switch await LocationProvider.currentLocation() {
            case let .found(coordinate):
                location = PickedLocation(latitude: coordinate.latitude, longitude: coordinate.longitude, address: nil)
            case .denied:
                errorMessage = t("booking.new.error_location_denied", ["driver": car.driver.firstName])
                return
            case .unavailable:
                errorMessage = t("booking.new.error_location_unavailable")
                return
            }
        }

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDestination = rideType == .destination
        let request = CreateRideRequest(
            carId: car.car.id,
            startsAt: slot.startsAt,
            durationMinutes: duration,
            meetingPointType: meetingPoint,
            meetingLatitude: location?.latitude,
            meetingLongitude: location?.longitude,
            meetingAddress: location?.address,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            type: rideType,
            destinationLatitude: isDestination ? destination?.latitude : nil,
            destinationLongitude: isDestination ? destination?.longitude : nil,
            destinationAddress: isDestination ? destination?.address : nil)

        do {
            let ride = try await rides.request(request)
            if ride.status == .awaitingPayment {
                await pay(for: ride)
            } else {
                createdRide = ride
            }
        } catch let error as APIError where error.code == "slot_unavailable" {
            // Someone else was faster: show fresh times.
            errorMessage = error.localizedDescription
            selectedSlot = nil
            await loadSlots()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shows Stripe's payment sheet for the new booking. If the rider backs out (or paying fails),
    /// the booking is cancelled at once so the time slot is free again, and they stay on this screen.
    private func pay(for ride: Ride) async {
        switch await RidePaymentFlow(rides: rides).pay(rideID: ride.id) {
        case let .paid(paid):
            createdRide = paid
        case .canceled:
            _ = try? await rides.cancel(ride.id)
        case let .failed(message):
            errorMessage = message
            _ = try? await rides.cancel(ride.id)
        }
    }

    // MARK: Helpers

    /// "2026-10-28" in the driver's time zone, the format the slots endpoint expects.
    private func apiDate(_ day: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static let weekdayNumbers = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
    ]
}

extension MeetingPointType {
    /// How the option is worded for the rider.
    func riderTitle(driver: String) -> String {
        switch self {
        case .driverComesToRider: t("meeting.rider.pick_me_up")
        case .riderComesToDriver: t("meeting.rider.go_to_driver", ["driver": driver])
        case .agreedLocation: t("meeting.rider.agree")
        }
    }

    func riderSubtitle(driver: String) -> String {
        switch self {
        case .driverComesToRider: t("meeting.rider.pick_me_up_pin_detail", ["driver": driver])
        case .riderComesToDriver: t("meeting.rider.go_to_driver_detail", ["driver": driver])
        case .agreedLocation: t("meeting.rider.agree_detail")
        }
    }
}

/// "30 min", "1 h", "1.5 h"…
func durationLabel(_ minutes: Int) -> String {
    minutes < 60
        ? t("common.minutes_short", ["value": minutes])
        : t("common.hours_short", ["value": (Double(minutes) / 60).formatted(.number.locale(Localizer.shared.locale).precision(.fractionLength(0...1)).locale(Localizer.shared.locale))])
}
