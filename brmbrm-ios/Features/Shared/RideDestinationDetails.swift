import CoreLocation
import SwiftUI

/// Destination rides: the type, where to, how far, the route, and the per-km price. Shown in both ride detail screens.
struct RideDestinationDetails: View {
    @Environment(\.openURL) private var openURL
    let ride: Ride

    var body: some View {
        if ride.isDestination, let destination = ride.destination {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    LabeledValue(label: t("route.destination"), value: destination.address ?? t("booking.new.pin_dropped"))
                    Spacer()
                    Button {
                        if let url = URL(string: "https://maps.apple.com/?daddr=\(destination.latitude),\(destination.longitude)") { openURL(url) }
                    } label: {
                        Label(t("ride.maps"), systemImage: "map.fill").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(ChipStyle(isSelected: false))
                }
                if let km = ride.distanceKm, let perKm = ride.pricePerKm {
                    LabeledValue(label: t("ride.distance"), value: t("ride.distance_value", [
                        "km": km.formatted(.number.precision(.fractionLength(1)).locale(Localizer.shared.locale)),
                        "price": perKm.price(ride.currency),
                    ]))
                }
                RouteMapView(from: pickup, to: CLLocationCoordinate2D(latitude: destination.latitude, longitude: destination.longitude))
            }
        }
    }

    private var pickup: CLLocationCoordinate2D? {
        guard let latitude = ride.meetingPoint.latitude, let longitude = ride.meetingPoint.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Driver only: price, BrmBrm's fee, what the driver earns, and where the payout stands.
struct RideEarningsSection: View {
    let earnings: RideEarnings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(t("payouts.ride_price"), earnings.price.price(earnings.currency))
            row(t("payouts.fee"), "−" + earnings.platformFee.price(earnings.currency))
            Divider()
            row(t("payouts.you_earn"), earnings.driverAmount.price(earnings.currency), bold: true)
            HStack(spacing: 6) {
                Image(systemName: earnings.payoutStatus == .sent ? "checkmark.circle.fill" : "clock")
                Text(statusText)
            }
            .font(.footnote)
            .foregroundStyle(earnings.payoutStatus == .waitingForSetup ? .orange : Theme.textSecondary)
        }
    }

    private var statusText: String {
        switch earnings.payoutStatus {
        case .scheduled:
            if let due = earnings.dueAt { return t("payouts.status.scheduled_at", ["time": due.localized(.dateTime.weekday(.abbreviated).hour().minute())]) }
            return earnings.payoutStatus.title
        case .sent:
            if let sent = earnings.sentAt { return t("payouts.status.sent_at", ["time": sent.localized(.dateTime.day().month(.abbreviated).hour().minute())]) }
            return earnings.payoutStatus.title
        default:
            return earnings.payoutStatus.title
        }
    }

    private func row(_ label: String, _ value: String, bold: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(bold ? .white : Theme.textSecondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(bold ? .body.weight(.bold) : .subheadline)
    }
}
