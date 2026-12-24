import Foundation
import Observation

/// One booking seen by the rider: keeps it fresh, cancels it, and sends the review.
@Observable
final class RideDetailModel {
    private(set) var ride: Ride
    private(set) var isCancelling = false
    private(set) var isSubmittingReview = false
    private(set) var reviewSent = false
    var rating = 0
    var comment = ""
    var errorMessage: String?

    private let rides: RidesService

    init(ride: Ride, rides: RidesService = RidesService()) {
        self.ride = ride
        self.rides = rides
        isConfirmingPayment = RidePaymentFlow.confirming.contains(ride.id)
    }

    var driverFirstName: String {
        ride.driver.displayName.split(separator: " ").first.map(String.init) ?? ride.driver.displayName
    }

    var canCancel: Bool {
        [.awaitingPayment, .requested, .confirmed].contains(ride.status)
    }

    /// What happens to the rider's money if they cancel now (mirrors the backend's rules).
    var cancelConsequence: String {
        switch ride.status {
        case .awaitingPayment, .requested:
            t("ride.rider.cancel_unconfirmed", ["driver": driverFirstName])
        case .confirmed:
            Date.now <= ride.refundDeadline
                ? t("ride.rider.cancel_refund", ["hours": hoursBeforeStart])
                : t("ride.rider.cancel_no_refund", ["hours": hoursBeforeStart])
        default:
            ""
        }
    }

    /// The free-cancellation window in hours, as the backend set it for this ride.
    private var hoursBeforeStart: Int { Int((ride.startsAt.timeIntervalSince(ride.refundDeadline) / 3600).rounded()) }

    /// Picks up changes made elsewhere, e.g. the driver confirming while this sheet is open.
    func refresh() async {
        // Unpaid as far as we know: have the backend check with Stripe, in case the money is held already
        // (the app was closed, or lost its connection, right after paying).
        if ride.status == .awaitingPayment, let checked = try? await rides.syncPayment(ride.id) {
            ride = checked
        } else if let fresh = try? await rides.ride(ride.id) {
            ride = fresh
        }
    }

    private(set) var isPaying = false

    /// The booking was made but never paid (e.g. the app was closed during payment).
    var canPay: Bool { ride.status == .awaitingPayment && !isConfirmingPayment }

    /// Stripe took the payment and the backend is still catching up, so paying again must not be offered.
    private(set) var isConfirmingPayment = false

    /// Runs while the screen is open: keeps asking until the backend has the payment too.
    func keepConfirmingPayment() async {
        while isConfirmingPayment, !Task.isCancelled {
            handle(await RidePaymentFlow(rides: rides).confirmPayment(ride.id, attempts: 1))
            if isConfirmingPayment { try? await Task.sleep(for: .seconds(3)) }
        }
    }

    private func handle(_ outcome: RidePaymentFlow.Outcome) {
        isConfirmingPayment = false
        switch outcome {
        case let .paid(paid):
            ride = paid
        case let .confirming(latest):
            if let latest { ride = latest }
            isConfirmingPayment = true
        case .canceled:
            break // still waiting for payment; the slot is released after 15 minutes if they don't pay
        case let .failed(message):
            errorMessage = message
        }
    }

    func pay() async {
        guard !isPaying else { return }
        isPaying = true
        errorMessage = nil
        defer { isPaying = false }
        let outcome = await RidePaymentFlow(rides: rides).pay(rideID: ride.id)
        handle(outcome)
        if case .failed = outcome { await refresh() }
    }

    func cancel() async {
        guard !isCancelling else { return }
        isCancelling = true
        errorMessage = nil
        defer { isCancelling = false }
        do {
            ride = try await rides.cancel(ride.id)
        } catch {
            errorMessage = error.localizedDescription
            await refresh()
        }
    }

    func submitReview() async {
        guard rating > 0, !isSubmittingReview else { return }
        isSubmittingReview = true
        errorMessage = nil
        defer { isSubmittingReview = false }
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await rides.review(ride.id, rating: rating, comment: trimmed.isEmpty ? nil : trimmed)
            reviewSent = true
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
