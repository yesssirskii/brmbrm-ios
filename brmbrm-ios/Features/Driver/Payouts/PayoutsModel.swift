import Foundation
import Observation

/// The driver's payouts screen: setup status, totals and recent payouts.
@Observable
final class PayoutsModel {
    enum State: Equatable {
        case loading, loaded
        case failed(String)
    }

    private(set) var payouts: DriverPayouts?
    private(set) var state: State = .loading
    private(set) var isOpeningLink = false
    var errorMessage: String?

    private let service: PayoutsService

    init(service: PayoutsService = PayoutsService()) {
        self.service = service
    }

    func load() async {
        if payouts == nil { state = .loading }
        do {
            payouts = try await service.payouts()
            state = .loaded
        } catch {
            if payouts == nil { state = .failed(error.localizedDescription) }
        }
    }

    /// Stripe's hosted setup page, or nil when there's nothing to fill in (the account is ready at once).
    func onboardingURL() async -> URL? {
        await link { try await service.onboardingLink() }
    }

    func dashboardURL() async -> URL? {
        await link { try await service.dashboardLink() }
    }

    private func link(_ fetch: () async throws -> PayoutLink) async -> URL? {
        guard !isOpeningLink else { return nil }
        isOpeningLink = true
        errorMessage = nil
        defer { isOpeningLink = false }
        do {
            let link = try await fetch()
            payouts = link.payouts
            state = .loaded
            return link.url.flatMap(URL.init(string:))
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
