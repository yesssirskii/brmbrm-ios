import Foundation

struct RidesService {
    enum View: String {
        case upcoming, past, requests
        /// Confirmed rides that were never started and got closed and refunded, from the last 7 days.
        case timedOut
    }

    var api: APIClient = .shared

    func list(_ view: View) async throws -> [Ride] {
        let page: Page<Ride> = try await api.get("/api/rides", query: ["view": view.rawValue, "pageSize": "50"])
        return page.items
    }

    func ride(_ rideID: Ride.ID) async throws -> Ride {
        try await api.get("/api/rides/\(rideID.uuidString)")
    }

    /// Books a ride. With real payments it starts as "awaitingPayment" until the rider pays
    /// (see `RidePaymentFlow`); with the backend's fake payments it's "requested" straight away.
    func request(_ request: CreateRideRequest) async throws -> Ride {
        try await api.post("/api/rides", body: request)
    }

    /// Price, distance and length of a destination ride. The backend works it out from Apple Maps.
    func quote(_ request: RideQuoteRequest) async throws -> RideQuote {
        try await api.post("/api/rides/quote", body: request)
    }

    /// What Stripe's payment sheet needs for a ride that's waiting for payment.
    func paymentSheet(_ rideID: Ride.ID) async throws -> PaymentSheetInfo {
        try await api.get("/api/rides/\(rideID.uuidString)/payment-sheet")
    }

    /// Asks the backend to check the payment with Stripe after the sheet closes.
    func syncPayment(_ rideID: Ride.ID) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/payment/sync")
    }

    func confirm(_ rideID: Ride.ID) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/confirm")
    }

    func decline(_ rideID: Ride.ID, reason: String? = nil) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/decline", body: ReasonRequest(reason: reason))
    }

    /// Driver: from 30 minutes before the start time.
    func start(_ rideID: Ride.ID) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/start")
    }

    func complete(_ rideID: Ride.ID) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/complete")
    }

    /// Rider: free (or full refund) until 12 h before a confirmed ride. Driver: always a full refund for the rider.
    func cancel(_ rideID: Ride.ID, reason: String? = nil) async throws -> Ride {
        try await api.post("/api/rides/\(rideID.uuidString)/cancel", body: ReasonRequest(reason: reason))
    }

    /// Rate the other person after a completed ride (once).
    func review(_ rideID: Ride.ID, rating: Int, comment: String?) async throws {
        let _: Review = try await api.post("/api/rides/\(rideID.uuidString)/reviews", body: ReviewRequest(rating: rating, comment: comment))
    }
}

nonisolated struct ReasonRequest: Encodable {
    let reason: String?
}

nonisolated struct ReviewRequest: Encodable {
    let rating: Int
    let comment: String?
}
