import Foundation

nonisolated struct TimeSlot: Codable, Hashable, Identifiable {
    let startsAt: Date
    let endsAt: Date

    var id: Date { startsAt }
}

/// `GET /api/cars/{id}/slots`: bookable start times on one day, plus the price for that duration.
nonisolated struct SlotsResponse: Codable {
    let carId: UUID
    let date: String
    let timeZoneId: String
    let durationMinutes: Int
    let price: Decimal
    let currency: String
    let slots: [TimeSlot]
    var freeCancellationHours: Int? = nil
}

/// Body of `POST /api/rides`. Optional fields that are nil are left out of the JSON.
nonisolated struct CreateRideRequest: Encodable {
    let carId: UUID
    let startsAt: Date
    let durationMinutes: Int
    let meetingPointType: MeetingPointType
    let meetingLatitude: Double?
    let meetingLongitude: Double?
    let meetingAddress: String?
    let note: String?
    var type: RideType = .joyride
    var destinationLatitude: Double? = nil
    var destinationLongitude: Double? = nil
    var destinationAddress: String? = nil
    /// The price on the button. The backend refuses the booking ("price_changed") when it no longer matches.
    var expectedPrice: Decimal? = nil
}

/// Body of `POST /api/rides/quote`: the price of a destination ride before booking.
nonisolated struct RideQuoteRequest: Encodable, Equatable {
    let carId: UUID
    let meetingPointType: MeetingPointType
    let pickupLatitude: Double?
    let pickupLongitude: Double?
    let destinationLatitude: Double
    let destinationLongitude: Double
}

/// What a destination ride will cost, and how long it blocks the driver (pass it to the slots endpoint).
nonisolated struct RideQuote: Codable, Hashable {
    let distanceKm: Decimal
    let travelMinutes: Int
    let durationMinutes: Int
    let pricePerKm: Decimal
    let price: Decimal
    let currency: String
    let freeCancellationHours: Int
}
