import Foundation

/// Driver payouts: setting up the Stripe payout account and the list of payouts.
struct PayoutsService {
    var api: APIClient = .shared

    func payouts() async throws -> DriverPayouts {
        try await api.get("/api/drivers/me/payouts")
    }

    /// A one-time link to Stripe's payout setup. Nil url: nothing to fill in (local fake payments).
    func onboardingLink() async throws -> PayoutLink {
        try await api.post("/api/drivers/me/payouts/onboarding-link")
    }

    /// A one-time link to the driver's Stripe Express dashboard.
    func dashboardLink() async throws -> PayoutLink {
        try await api.post("/api/drivers/me/payouts/dashboard-link")
    }
}

nonisolated struct DriverPayouts: Decodable, Hashable {
    let hasAccount: Bool
    let payoutsEnabled: Bool
    let hasDashboard: Bool
    let commissionPercent: Decimal
    let pendingAmount: Decimal
    let paidAmount: Decimal
    let currency: String
    let items: [PayoutItem]
}

nonisolated struct PayoutItem: Decodable, Hashable, Identifiable {
    let rideId: UUID
    let rideType: RideType
    let startsAt: Date
    let carName: String
    let price: Decimal
    let platformFee: Decimal
    let driverAmount: Decimal
    let currency: String
    let status: PayoutStatus
    let dueAt: Date?
    let sentAt: Date?

    var id: UUID { rideId }
}

nonisolated struct PayoutLink: Decodable {
    let url: String?
    let payouts: DriverPayouts
}
