import AuthenticationServices
import SwiftUI

/// Profile › Payouts (drivers): set up where BrmBrm sends your earnings, and see what's been paid.
struct PayoutsView: View {
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.openURL) private var openURL
    @State private var model = PayoutsModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch model.state {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                case let .failed(message):
                    VStack(spacing: 10) {
                        Text(message).font(.footnote).foregroundStyle(Theme.textSecondary)
                        Button(t("common.try_again")) { Task { await model.load() } }
                            .buttonStyle(ChipStyle(isSelected: false))
                    }
                    .frame(maxWidth: .infinity, minHeight: 200)
                case .loaded:
                    if let payouts = model.payouts {
                        setup(payouts)
                        totals(payouts)
                        history(payouts)
                    }
                }
                FormError(message: model.errorMessage)
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, 8)
        }
        .background { RedGlow().ignoresSafeArea() }
        .navigationTitle(t("payouts.title"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    // MARK: Sections

    private func setup(_ payouts: DriverPayouts) -> some View {
        BookingSection(t("payouts.account")) {
            VStack(alignment: .leading, spacing: 14) {
                if payouts.payoutsEnabled {
                    Label(t("payouts.ready"), systemImage: "checkmark.seal.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.available)
                    Text(t("payouts.how_it_works", ["percent": percent(payouts.commissionPercent)]))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    if payouts.hasDashboard {
                        Button(t("payouts.open_dashboard")) { Task { await openDashboard() } }
                            .buttonStyle(.secondary)
                            .disabled(model.isOpeningLink)
                    }
                } else {
                    Label(payouts.hasAccount ? t("payouts.continue_setup_title") : t("payouts.setup_title"), systemImage: "building.columns.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text(t("payouts.setup_detail", ["percent": percent(payouts.commissionPercent)]))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Button(payouts.hasAccount ? t("payouts.continue_setup") : t("payouts.setup")) {
                        Task { await startSetup() }
                    }
                    .buttonStyle(.primary(isLoading: model.isOpeningLink))
                    .disabled(model.isOpeningLink)
                }
            }
        }
    }

    private func totals(_ payouts: DriverPayouts) -> some View {
        HStack(spacing: 12) {
            total(t("payouts.pending"), payouts.pendingAmount.price(payouts.currency))
            total(t("payouts.paid"), payouts.paidAmount.price(payouts.currency))
        }
    }

    private func total(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(Theme.textSecondary)
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    @ViewBuilder
    private func history(_ payouts: DriverPayouts) -> some View {
        BookingSection(t("payouts.history")) {
            if payouts.items.isEmpty {
                Text(t("payouts.empty")).font(.footnote).foregroundStyle(Theme.textSecondary)
            } else {
                VStack(spacing: 14) {
                    ForEach(payouts.items) { item in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.carName).font(.subheadline.weight(.semibold))
                                Text("\(item.rideType.title) · \(item.startsAt.localized(.dateTime.day().month(.abbreviated).hour().minute()))")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                Text(item.status.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(item.status == .sent ? Theme.available : item.status == .waitingForSetup ? .orange : Theme.textSecondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(item.driverAmount.price(item.currency)).font(.subheadline.weight(.bold)).monospacedDigit()
                                Text(t("payouts.of_price", ["price": item.price.price(item.currency)]))
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Actions

    /// Opens Stripe's setup in an in-app web session. Stripe sends the driver back to brmbrm://payouts,
    /// which closes the session; then the status is reloaded.
    private func startSetup() async {
        guard let url = await model.onboardingURL() else { return }
        _ = try? await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "brmbrm", preferredBrowserSession: .shared)
        await model.load()
    }

    private func openDashboard() async {
        if let url = await model.dashboardURL() { openURL(url) }
    }

    private func percent(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Localizer.shared.locale))
    }
}
