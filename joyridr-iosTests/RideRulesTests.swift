import Foundation
import Testing
@testable import joyridr_ios

/// Example tests with Swift Testing: the rider's rules for a ride (can they pay, can they cancel,
/// and what happens to their money if they do).
///
/// How a test is built — "Arrange, Act, Assert":
///   1. Arrange: make the data the code needs (here, a `Ride` via `Ride.sample`).
///   2. Act: call the code being tested.
///   3. Assert: check the result with `#expect` (or `#require` to stop the test when it fails).
///
/// Run them with ⌘U (all tests), or click the diamond next to any `@Test` / `@Suite` to run just that one.
@MainActor // RideDetailModel lives on the main actor (the app's default isolation), so the tests do too.
@Suite("Rider's ride rules")
struct RideRulesTests {

    // MARK: A plain test

    @Test("A ride waiting for payment shows the Pay button")
    func awaitingPaymentCanPay() {
        let model = RideDetailModel(ride: .sample(status: .awaitingPayment))

        #expect(model.canPay)
    }

    // MARK: Parameterized tests: one test, run once per argument

    /// Swift Testing runs this once per status and reports each one separately,
    /// so you see exactly which status failed.
    @Test("Riders can cancel until the ride starts", arguments: [RideStatus.awaitingPayment, .requested, .confirmed])
    func canCancelBeforeStart(status: RideStatus) {
        let model = RideDetailModel(ride: .sample(status: status))

        #expect(model.canCancel)
        #expect(model.canPay == (status == .awaitingPayment))
    }

    @Test("Riders can't cancel once it's started or over",
          arguments: [RideStatus.inProgress, .completed, .declined, .cancelled, .expired])
    func cannotCancelAfterStart(status: RideStatus) {
        let model = RideDetailModel(ride: .sample(status: status))

        #expect(!model.canCancel)
        #expect(!model.canPay)
    }

    // MARK: Testing a business rule at its edges

    /// The 12-hour rule: a confirmed ride cancelled 12 h or more before it starts is refunded.
    /// `Ride.sample` has no `freeCancellationUntil` from the backend, so the app falls back to 12 h.
    /// Good tests check both sides of a cutoff, because "off by one" bugs live right there.
    @Test("Confirmed ride cancelled 13 hours ahead is refunded")
    func refundWellBeforeStart() {
        let model = RideDetailModel(ride: .sample(status: .confirmed, startsInHours: 13))

        // Compare with the same localized text the app shows, so the test passes in English and Croatian.
        #expect(model.cancelConsequence == t("ride.rider.cancel_refund", ["hours": 12]))
    }

    @Test("Confirmed ride cancelled 11 hours ahead is not refunded")
    func noRefundCloseToStart() {
        let model = RideDetailModel(ride: .sample(status: .confirmed, startsInHours: 11))

        #expect(model.cancelConsequence == t("ride.rider.cancel_no_refund", ["hours": 12]))
    }

    /// Rides booked under an older rule carry their own deadline from the backend, and that wins over the 12 h default.
    @Test("The backend's free-cancellation deadline wins over the default")
    func backendDeadlineWins() {
        var ride = Ride.sample(status: .confirmed, startsInHours: 13)
        ride.freeCancellationUntil = ride.startsAt.addingTimeInterval(-24 * 3600)
        let model = RideDetailModel(ride: ride)

        #expect(model.cancelConsequence == t("ride.rider.cancel_no_refund", ["hours": 24]))
    }

    // MARK: Testing a computed property on a model

    @Test("A ride the backend closed on its own counts as timed out")
    func timedOut() {
        let closedByBackend = Ride.sample(status: .cancelled, cancelledByMe: nil)
        let cancelledByRider = Ride.sample(status: .cancelled, cancelledByMe: true)
        let cancelledByDriver = Ride.sample(status: .cancelled, cancelledByMe: false)

        #expect(closedByBackend.isTimedOut)
        #expect(!cancelledByRider.isTimedOut)
        #expect(!cancelledByDriver.isTimedOut)
    }
}

// MARK: - Test data

/// A "fixture": a helper that builds a valid `Ride` with sensible defaults, so each test only spells out
/// the parts it cares about (status, start time…). Lives in the test target, so the app never ships it.
extension Ride {
    static func sample(
        status: RideStatus,
        startsInHours: Double = 48,
        cancelledByMe: Bool? = nil
    ) -> Ride {
        let startsAt = Date.now.addingTimeInterval(startsInHours * 3600)
        let person = RideParticipant(id: UUID(), displayName: "Test Driver", avatarUrl: nil,
                                     ratingAverage: 5, ratingCount: 1, phoneNumber: nil)
        return Ride(
            id: UUID(),
            status: status,
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(3600),
            durationMinutes: 60,
            car: CarSummary(id: UUID(), make: "Porsche", model: "911 GT3", year: 2024, color: "White",
                            category: .sportsCar, horsepower: 510, passengerSeats: 1,
                            pricePerHour: 180, currency: "EUR", photoUrl: nil),
            rider: person,
            driver: person,
            meetingPoint: MeetingPoint(type: .agreedLocation, latitude: nil, longitude: nil, address: nil),
            riderNote: nil,
            price: 180,
            currency: "EUR",
            respondBy: nil,
            createdAt: .now,
            confirmedAt: nil,
            declineReason: nil,
            cancelledAt: nil,
            cancelledByMe: cancelledByMe,
            cancellationReason: nil,
            completedAt: nil,
            payment: nil,
            canReview: false)
    }
}
