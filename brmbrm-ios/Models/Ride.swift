import Foundation

nonisolated enum RideStatus: String, Codable, Hashable {
    case awaitingPayment, requested, confirmed, inProgress, completed, declined, cancelled, expired
}

/// Joyride: time in the car, priced per hour. Destination ride: pickup → destination, priced per km.
nonisolated enum RideType: String, Codable, Hashable, CaseIterable {
    case joyride, destination

    var title: String { self == .joyride ? t("ride_type.joyride") : t("ride_type.destination") }
}

nonisolated enum MeetingPointType: String, Codable, Hashable, CaseIterable {
    case driverComesToRider, riderComesToDriver, agreedLocation

    var title: String {
        switch self {
        case .driverComesToRider: t("meeting.type.driver_comes")
        case .riderComesToDriver: t("meeting.type.rider_comes")
        case .agreedLocation: t("meeting.type.agreed")
        }
    }
}

nonisolated struct RideParticipant: Codable, Hashable, Identifiable {
    let id: UUID
    let displayName: String
    let avatarUrl: String?
    let ratingAverage: Double
    let ratingCount: Int
    let phoneNumber: String?
}

nonisolated struct MeetingPoint: Codable, Hashable {
    let type: MeetingPointType
    let latitude: Double?
    let longitude: Double?
    let address: String?
}

nonisolated struct RideDestination: Codable, Hashable {
    let latitude: Double
    let longitude: Double
    let address: String?
}

/// Where the driver's share of a ride stands.
nonisolated enum PayoutStatus: String, Codable, Hashable {
    case notDue, scheduled, waitingForSetup, sent, none

    var title: String {
        switch self {
        case .notDue: t("payouts.status.not_due")
        case .scheduled: t("payouts.status.scheduled")
        case .waitingForSetup: t("payouts.status.waiting_for_setup")
        case .sent: t("payouts.status.sent")
        case .none: t("payouts.status.none")
        }
    }
}

/// Driver only: how the price is split between BrmBrm and the driver.
nonisolated struct RideEarnings: Codable, Hashable {
    let price: Decimal
    let platformFee: Decimal
    let driverAmount: Decimal
    let currency: String
    let payoutStatus: PayoutStatus
    let dueAt: Date?
    let sentAt: Date?
}

nonisolated enum PaymentStatus: String, Codable, Hashable {
    case pending, authorized, captured, voided, refunded, partiallyRefunded, failed
}

nonisolated struct RidePayment: Codable, Hashable {
    let status: PaymentStatus
    let amount: Decimal
    let refundedAmount: Decimal
    let currency: String
}

/// A booking, as returned by `GET /api/rides` and `GET /api/rides/{id}`.
nonisolated struct Ride: Codable, Hashable, Identifiable {
    let id: UUID
    let status: RideStatus
    let startsAt: Date
    let endsAt: Date
    let durationMinutes: Int
    let car: CarSummary
    let rider: RideParticipant
    let driver: RideParticipant
    let meetingPoint: MeetingPoint
    let riderNote: String?
    let price: Decimal
    let currency: String
    let respondBy: Date?
    let createdAt: Date
    let confirmedAt: Date?
    let declineReason: String?
    let cancelledAt: Date?
    /// True if the logged-in user cancelled it, false if the other person did. Nil if it wasn't cancelled,
    /// or if the backend closed it on its own (see `isTimedOut`).
    let cancelledByMe: Bool?
    let cancellationReason: String?
    let completedAt: Date?
    let payment: RidePayment?
    /// Completed and not reviewed by the logged-in user yet.
    let canReview: Bool

    // Added with destination rides. Optional so older payloads (and test fixtures) still work.
    var type: RideType? = nil
    var destination: RideDestination? = nil
    var distanceKm: Decimal? = nil
    var pricePerKm: Decimal? = nil
    /// The rider gets a full refund when cancelling before this.
    var freeCancellationUntil: Date? = nil
    /// Only for the ride's driver.
    var earnings: RideEarnings? = nil

    /// The driver's time zone, where the ride happens.
    var timeZoneId: String? = nil

    var timeZone: TimeZone { timeZoneId.flatMap(TimeZone.init(identifier:)) ?? .current }

    /// A time of this ride as the clock shows it where the ride happens, wherever the phone is.
    func format(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return date.localized(style)
    }

    /// For "today" and "tomorrow" where the ride happens.
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// "10:00"
    func time(_ date: Date) -> String { format(date, .dateTime.hour().minute()) }

    /// "10:00–11:00", and whose time that is when the phone's clock says something else.
    var timeRange: String {
        let range = "\(time(startsAt))–\(time(endsAt))"
        guard timeZone.secondsFromGMT(for: startsAt) != TimeZone.current.secondsFromGMT(for: startsAt) else { return range }
        let city = timeZone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? timeZone.identifier
        return "\(range) (\(t("ride.time_zone", ["place": city])))"
    }

    var rideType: RideType { type ?? .joyride }
    var isDestination: Bool { rideType == .destination }

    /// The backend sends it; the fallback mirrors its 12-hour rule.
    var refundDeadline: Date { freeCancellationUntil ?? startsAt.addingTimeInterval(-12 * 3600) }

    /// Confirmed but never started, so the backend closed it once its time was over and refunded the rider.
    /// Nobody cancelled it, which is how it's told apart from a normal cancellation.
    var isTimedOut: Bool { status == .cancelled && cancelledByMe == nil }
}

nonisolated struct UnreadCount: Decodable {
    let count: Int
}
