import Observation
import SwiftUI

/// Read-only details about the car and its driver, opened from the ⓘ button in the booking sheet.
struct CarInfoSheet: View {
    let carID: UUID
    let driverID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var model = CarInfoModel()
    @State private var reportTarget: ReportTarget?
    @State private var confirmBlock = false
    @State private var blockError: String?
    @State private var blocked = false

    var body: some View {
        NavigationStack {
            ScrollView {
                switch model.state {
                case .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                case let .failed(message):
                    ContentUnavailableView(t("booking.car_info.load_failed"), systemImage: "exclamationmark.triangle", description: Text(message))
                case let .loaded(car, driver):
                    content(car: car, driver: driver)
                }
            }
            .background { RedGlow().ignoresSafeArea() }
            .navigationTitle(t("booking.car_info.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
                if case let .loaded(_, driver) = model.state {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu(t("common.more"), systemImage: "ellipsis") {
                            Button(t("moderation.report_name", ["name": driver.driver.displayName]), systemImage: "flag") {
                                reportTarget = .user(id: driver.driver.id, name: driver.driver.displayName)
                            }
                            Button(t("moderation.block_name", ["name": driver.driver.displayName]), systemImage: "hand.raised", role: .destructive) {
                                confirmBlock = true
                            }
                        }
                    }
                }
            }
            .sheet(item: $reportTarget) { target in
                ReportSheet(target: target) { _ in blocked = true }
            }
            .alert(t("booking.car_info.block_title"), isPresented: $confirmBlock) {
                Button(t("common.cancel"), role: .cancel) {}
                Button(t("moderation.block"), role: .destructive, action: blockDriver)
            } message: {
                Text(t("booking.car_info.block_message"))
            }
            .alert(t("booking.car_info.blocked_title"), isPresented: $blocked) {
                Button(t("common.ok")) { dismiss() }
            } message: {
                Text(t("booking.car_info.blocked_message"))
            }
            .alert(t("moderation.block_failed"), isPresented: Binding(get: { blockError != nil }, set: { if !$0 { blockError = nil } })) {
                Button(t("common.ok"), role: .cancel) {}
            } message: {
                Text(blockError ?? "")
            }
        }
        .tint(.white)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await model.load(carID: carID, driverID: driverID) }
    }

    /// Only for cars offered for destination rides, so riders don't read the per-km price as the joyride price.
    private func destinationPrice(_ perKm: Decimal, currency: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.title3)
                .foregroundStyle(Theme.accentRed)
            VStack(alignment: .leading, spacing: 2) {
                Text(t("booking.car_info.destination_price", ["price": perKm.price(currency)]))
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(t("booking.car_info.destination_note"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .accessibilityElement(children: .combine)
    }

    private func content(car: CarDetail, driver: PublicDriverProfile) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            photos(car)

            VStack(alignment: .leading, spacing: 4) {
                Text(car.name)
                    .displayTitle(22)
                Text("\(String(car.year)) · \(car.color) · \(car.category.title)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                SpecTile(systemImage: "bolt.fill", value: "\(car.horsepower)", label: t("cars.spec.hp"))
                SpecTile(systemImage: "gauge.with.dots.needle.67percent",
                         value: car.zeroToHundredSeconds.map { "\($0.formatted(.number.locale(Localizer.shared.locale))) s" } ?? "—", label: t("cars.spec.zero_to_hundred"))
                SpecTile(systemImage: "speedometer", value: car.topSpeedKmh.map { "\($0)" } ?? "—", label: t("cars.spec.top_speed"))
                SpecTile(systemImage: "person.2.fill", value: "\(car.passengerSeats)", label: t("cars.spec.seats", count: car.passengerSeats))
                SpecTile(systemImage: "gearshift.layout.sixspeed", value: car.transmission.title, label: t("cars.spec.gearbox"))
                SpecTile(systemImage: "eurosign", value: car.pricePerHour.price(car.currency), label: t("cars.spec.per_hour"))
            }

            if let perKm = car.pricePerKm {
                destinationPrice(perKm, currency: car.currency)
            }

            if let description = car.description, !description.isEmpty {
                Text(description)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary.opacity(0.9))
            }

            SectionTitle(title: t("booking.car_info.driver"))
            driverCard(driver)

            if !driver.recentReviews.isEmpty {
                SectionTitle(title: t("reviews.title"))
                VStack(spacing: 12) {
                    ForEach(driver.recentReviews.prefix(3)) { review in
                        ReviewRow(review: review) { reportTarget = .review(review) }
                    }
                }
            }
        }
        .padding(.horizontal, Theme.horizontalPadding)
        .padding(.bottom, 30)
    }

    @ViewBuilder
    private func photos(_ car: CarDetail) -> some View {
        if car.photos.isEmpty {
            RemoteImage(path: nil)
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        } else {
            TabView {
                ForEach(car.photos.sorted { $0.sortOrder < $1.sortOrder }) { photo in
                    RemoteImage(path: photo.url)
                }
            }
            .tabViewStyle(.page)
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }

    private func driverCard(_ profile: PublicDriverProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                RemoteImage(path: profile.driver.avatarUrl, placeholder: "person.fill")
                    .frame(width: 56, height: 56)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(profile.driver.displayName)
                            .font(.headline)
                        if profile.driver.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Theme.accentRed)
                                .accessibilityLabel(t("booking.car_info.verified"))
                        }
                    }
                    Text("\(profile.driver.ratingText) · \(t("rides.count", count: profile.completedRides))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Text([profile.driver.city, t("profile.member_since_date", ["date": profile.memberSince.localized(.dateTime.month(.abbreviated).year())])]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if let bio = profile.bio, !bio.isEmpty {
                Text(bio)
                    .font(.subheadline)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func blockDriver() {
        guard case let .loaded(_, driver) = model.state else { return }
        Task {
            do {
                try await ModerationService().block(driver.driver.id)
                blocked = true
            } catch {
                blockError = error.localizedDescription
            }
        }
    }
}

/// Icon, value and label in a small grey tile ("830 hp"). Also used in the admin car review.
struct SpecTile: View {
    let systemImage: String
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.accentRed)
            Text(value)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 92)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

private struct ReviewRow: View {
    let review: Review
    let onReport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(repeating: "★", count: review.rating) + String(repeating: "☆", count: 5 - review.rating))
                    .foregroundStyle(Theme.accentRed)
                    .accessibilityLabel(t("reviews.out_of_five", ["rating": review.rating]))
                Spacer()
                Text(review.createdAt.localized(.dateTime.day().month(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Menu {
                    Button(t("moderation.report_review"), systemImage: "flag", action: onReport)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28, height: 22)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(t("common.more"))
            }
            if let comment = review.comment, !comment.isEmpty {
                Text(comment)
                    .font(.subheadline)
            }
            Text(review.authorName)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Loads the car and the driver's public profile at the same time.
@Observable
final class CarInfoModel {
    enum State {
        case loading
        case loaded(CarDetail, PublicDriverProfile)
        case failed(String)
    }

    private(set) var state: State = .loading

    private let cars: CarsService
    private let drivers: DriversService

    init(cars: CarsService = CarsService(), drivers: DriversService = DriversService()) {
        self.cars = cars
        self.drivers = drivers
    }

    func load(carID: UUID, driverID: UUID) async {
        do {
            async let car = cars.car(carID)
            async let driver = drivers.profile(driverID)
            state = .loaded(try await car, try await driver)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
