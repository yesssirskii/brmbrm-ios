import StripePaymentSheet
import SwiftUI
import UIKit

/// Pays for a ride with Stripe's payment sheet (cards and Apple Pay).
///
/// 1. The backend gives us the payment's client secret and Stripe's publishable key (`payment-sheet`).
/// 2. Stripe's sheet takes the card or Apple Pay. The money is only held; it's taken when the driver confirms.
/// 3. We ask the backend to check with Stripe (`payment/sync`), which sends the request to the driver.
///    Stripe's webhook does the same on the server, so whichever is first wins.
struct RidePaymentFlow {
    enum Outcome {
        /// The money is held and the driver has the request.
        case paid(Ride)
        /// Stripe took the payment, but our backend hasn't confirmed it yet (bad connection, or Stripe is slow).
        /// The money is held, so never call this a failure, cancel the ride or offer to pay again: keep asking.
        /// The ride is nil when the backend couldn't be reached at all.
        case confirming(Ride?)
        /// The rider closed the sheet.
        case canceled
        case failed(String)
    }

    var rides = RidesService()

    /// Stripe's sheet is on screen. Nothing may close it from outside (see `RootView`).
    @MainActor private(set) static var isPresentingSheet = false
    /// Rides Stripe took the payment for that the backend hasn't confirmed yet, so no screen offers to pay again.
    /// Kept on the phone, so it survives the app being closed right after paying.
    @MainActor private(set) static var confirming: Set<Ride.ID> {
        get { Set((UserDefaults.standard.stringArray(forKey: confirmingKey) ?? []).compactMap(UUID.init(uuidString:))) }
        set { UserDefaults.standard.set(newValue.map(\.uuidString), forKey: confirmingKey) }
    }
    private static let confirmingKey = "ridesConfirmingPayment"

    @MainActor
    func pay(rideID: Ride.ID) async -> Outcome {
        do {
            let info = try await rides.paymentSheet(rideID)
            let result = await present(makeSheet(info))
            switch result {
            case .completed:
                return await confirmPayment(rideID)
            case .canceled:
                return .canceled
            case let .failed(error):
                // The sheet also fails when the ride is paid already, or when the answer to a payment got lost.
                if await isHeld(info) { return await confirmPayment(rideID) }
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Whether Stripe has the money, whatever the sheet said.
    @MainActor
    private func isHeld(_ info: PaymentSheetInfo) async -> Bool {
        await withCheckedContinuation { continuation in
            STPAPIClient.shared.retrievePaymentIntent(withClientSecret: info.clientSecret) { intent, _ in
                continuation.resume(returning: intent?.status == .requiresCapture || intent?.status == .succeeded)
            }
        }
    }

    @MainActor
    private func makeSheet(_ info: PaymentSheetInfo) -> PaymentSheet {
        STPAPIClient.shared.publishableKey = info.publishableKey

        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = info.merchantDisplayName
        configuration.style = .alwaysDark
        configuration.appearance.colors.primary = UIColor(Theme.accentRed)
        configuration.allowsDelayedPaymentMethods = false
        // Apple Pay appears once the app has the Apple Pay capability with this merchant ID (see README).
        if !info.applePayMerchantId.isEmpty {
            configuration.applePay = .init(merchantId: info.applePayMerchantId, merchantCountryCode: info.merchantCountryCode)
        }
        return PaymentSheet(paymentIntentClientSecret: info.clientSecret, configuration: configuration)
    }

    /// Shows the sheet over whatever is on screen (our own sheets included) and waits for the rider.
    @MainActor
    private func present(_ sheet: PaymentSheet) async -> PaymentSheetResult {
        guard let presenter = Self.topViewController() else {
            return .failed(error: APIError.invalidResponse)
        }
        Self.isPresentingSheet = true
        defer { Self.isPresentingSheet = false }
        return await withCheckedContinuation { continuation in
            sheet.present(from: presenter) { result in continuation.resume(returning: result) }
        }
    }

    /// Asks the backend to check the payment with Stripe. Only for after Stripe said it went through, so an
    /// error here (no connection, a server hiccup) means "not known yet", never "not paid".
    @MainActor
    func confirmPayment(_ rideID: Ride.ID, attempts: Int = 4, delay: Duration = .seconds(1)) async -> Outcome {
        Self.confirming.insert(rideID)
        var latest: Ride?
        for attempt in 0..<attempts {
            if attempt > 0 { try? await Task.sleep(for: delay) }
            guard let ride = try? await rides.syncPayment(rideID) else { continue }
            latest = ride
            switch ride.status {
            case .awaitingPayment:
                continue
            case .expired, .cancelled, .declined:
                // Closed before the payment arrived. The backend releases the hold.
                Self.confirming.remove(rideID)
                return .failed(t("booking.new.error_paid_too_late"))
            default:
                Self.confirming.remove(rideID)
                return .paid(ride)
            }
        }
        return .confirming(latest)
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

/// What `GET /api/rides/{id}/payment-sheet` returns.
nonisolated struct PaymentSheetInfo: Decodable {
    let clientSecret: String
    let publishableKey: String
    let merchantDisplayName: String
    let applePayMerchantId: String
    let merchantCountryCode: String
    let amount: Decimal
    let currency: String
}
