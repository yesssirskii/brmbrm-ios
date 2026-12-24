import SwiftUI

/// Shown in the booking sheet after the request went through.
struct RequestSentView: View {
    let ride: Ride
    let timeZone: TimeZone
    let onDone: () -> Void
    var onViewRides: (() -> Void)?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            RacingStripes().ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer()
                Image(systemName: "flag.checkered")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(26)
                    .glassEffect(.regular, in: Circle())

                Text(ride.status == .awaitingPayment ? t("booking.sent.confirming_title") : t("booking.sent.title"))
                    .displayTitle(26)
                    .multilineTextAlignment(.center)

                Text(waitingText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                GlowCard {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledValue(label: t("booking.sent.car"), value: t("booking.sent.car_with", ["car": ride.car.name, "driver": ride.driver.displayName]))
                        LabeledValue(label: t("ride.when"), value: whenText)
                        LabeledValue(label: t("ride.meeting_point"), value: meetingText)
                        if ride.isDestination, let destination = ride.destination {
                            LabeledValue(label: t("route.destination"), value: [
                                destination.address ?? t("booking.new.pin_dropped"),
                                ride.distanceKm.map { t("booking.new.distance", ["km": $0.formatted(.number.precision(.fractionLength(1)).locale(Localizer.shared.locale))]) },
                            ].compactMap { $0 }.joined(separator: " · "))
                        }
                        LabeledValue(label: t("ride.price"), value: ride.price.price(ride.currency))
                    }
                }

                Spacer()
                VStack(spacing: 12) {
                    Button(t("common.done"), action: onDone)
                        .buttonStyle(.primary)
                    if let onViewRides {
                        Button(t("booking.sent.see_rides"), action: onViewRides)
                            .buttonStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.bottom, 12)
        }
    }

    private func format(_ date: Date, _ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return date.localized(style)
    }

    private var waitingText: String {
        // Paid, but the backend hasn't confirmed it yet; the booking sheet keeps asking.
        if ride.status == .awaitingPayment { return t("booking.sent.confirming") }
        guard let respondBy = ride.respondBy else { return t("booking.sent.waiting_unknown") }
        return t("ride.rider.waiting_until", ["driver": ride.driver.displayName, "time": format(respondBy, .dateTime.weekday(.abbreviated).hour().minute())])
    }

    private var whenText: String {
        "\(format(ride.startsAt, .dateTime.weekday(.wide).day().month(.wide))), \(format(ride.startsAt, .dateTime.hour().minute()))–\(format(ride.endsAt, .dateTime.hour().minute()))"
    }

    private var meetingText: String {
        let driver = ride.driver.displayName.split(separator: " ").first.map(String.init) ?? ride.driver.displayName
        let title = ride.meetingPoint.type.riderTitle(driver: driver)
        if let address = ride.meetingPoint.address, !address.isEmpty {
            return "\(title): \(address)"
        }
        return title
    }
}
