import SwiftUI

/// "BRMBRM" wordmark with the notifications bell and the profile button, at the top of both home screens.
/// The bell shows when a `NotificationBadge` is in the environment and opens the inbox with a zoom.
/// The profile button opens the profile sheet the same way.
struct HomeHeader: View {
    @Environment(NotificationBadge.self) private var badge: NotificationBadge?
    @Environment(SessionStore.self) private var session
    @State private var showNotifications = false
    @State private var showProfile = false
    @State private var logOutAfterProfileCloses = false
    @Namespace private var headerTransition
    @Environment(\.homePullDistance) private var pullDistance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The wordmark's own width, and the width it may grow into (up to the gap before the bell).
    @State private var wordmarkWidth: CGFloat = 0
    @State private var wordmarkRoom: CGFloat = 0

    var body: some View {
        HStack(spacing: 10) {
            Text("BRMBRM")
                .font(Theme.display(34))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wordmarkWidth = $0 }
                .scaleEffect(wordmarkScale, anchor: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wordmarkRoom = $0 }
                .padding(.trailing, 26) // with the HStack spacing, the same 36pt minimum gap the Spacer gave
                .accessibilityAddTraits(.isHeader)
            if let badge {
                CircleIconButton(systemImage: "bell", accessibilityLabel: t("notifications.title")) { showNotifications = true }
                    .overlay(alignment: .topTrailing) {
                        CountBadge(count: badge.unreadCount)
                            .offset(x: 4, y: -4)
                    }
                    .accessibilityValue(badge.unreadCount > 0 ? t("common.unread", count: badge.unreadCount) : "")
                    .matchedTransitionSource(id: "bell", in: headerTransition)
            }
            ProfileButton(avatarUrl: session.me?.user.avatarUrl) { showProfile = true }
                .matchedTransitionSource(id: "profile", in: headerTransition)
        }
        .sheet(isPresented: $showNotifications, onDismiss: { Task { await badge?.refresh() } }) {
            NotificationsView()
                .navigationTransition(.zoom(sourceID: "bell", in: headerTransition))
        }
        // Logging out closes the sheet first and only signs out once it has gone. Signing out while it was
        // still up swapped the whole screen underneath it mid-animation, which stuttered.
        .sheet(isPresented: $showProfile, onDismiss: {
            guard logOutAfterProfileCloses else { return }
            logOutAfterProfileCloses = false
            Task { await session.logout() }
        }) {
            ProfileView(onLogOut: {
                logOutAfterProfileCloses = true
                showProfile = false
            })
            .navigationTransition(.zoom(sourceID: "profile", in: headerTransition))
        }
    }

    /// Pulling the screen down (pull to refresh) grows the wordmark from its left edge. It eases towards its
    /// biggest size instead of growing forever, and never past the room it has, so it can't reach the bell.
    private var wordmarkScale: CGFloat {
        guard !reduceMotion, pullDistance > 0, wordmarkWidth > 0 else { return 1 }
        let maxScale = min(1.3, (wordmarkRoom + 16) / wordmarkWidth)
        guard maxScale > 1 else { return 1 }
        return 1 + (maxScale - 1) * (1 - exp(-pullDistance / 90))
    }
}

extension EnvironmentValues {
    /// How far the home screen's scroll view is pulled down past its top, in points (0 at rest).
    @Entry var homePullDistance: CGFloat = 0
}

/// Measures how far a home screen's scroll view is pulled down and passes it to the `HomeHeader` inside it.
private struct HomePullTracker: ViewModifier {
    @State private var pull: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, newPull in
                pull = newPull
            }
            .environment(\.homePullDistance, pull)
    }
}

extension View {
    /// Put on a home screen's `ScrollView` so its `HomeHeader` wordmark grows when pulled down.
    func tracksHomePull() -> some View {
        modifier(HomePullTracker())
    }
}

/// The header's profile button: your profile picture with a white ring, or the person icon when you haven't
/// added one (it also shows while the picture is loading, or if it can't be loaded).
struct ProfileButton: View {
    let avatarUrl: String?
    var size: CGFloat = 52
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            AsyncImage(url: AppConfig.url(for: avatarUrl)) { phase in
                if let image = phase.image {
                    image.resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                        .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
                } else {
                    Image(systemName: "person")
                        .font(.system(size: size * 0.4, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                }
            }
        }
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(t("profile.title"))
    }
}

/// Section title with an optional subtitle ("AVAILABLE DRIVERS / Choose your next ride").
struct SectionTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .displayTitle(15)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Dark pill with an icon ("Zagreb, 30km", "Popularity").
struct FilterPill: View {
    let systemImage: String
    let title: String
    /// Stretch to share the row's width, or just fit the text.
    var fillsWidth = true
    /// When used as a toggle (e.g. Upcoming / Past), the unselected pill is dimmed.
    var isSelected = true
    /// Narrower sides for a row of three pills (My rides).
    var horizontalPadding: CGFloat = 18

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
            Text(title)
                .lineLimit(1)
                // Three pills in a row (My rides) are tight with longer Croatian words.
                .minimumScaleFactor(0.75)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isSelected ? .white : Theme.textSecondary)
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
        .background {
            RedGlow()
                .opacity(isSelected ? 1 : 0.3)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(.white.opacity(isSelected ? 0.18 : 0.08), lineWidth: 1))
    }
}

/// Rounded card with the dark red glow, used for lists.
struct GlowCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RedGlow().clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
            }
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

/// Image loaded from the backend (car photo, avatar), with an icon while loading or if there's none.
struct RemoteImage: View {
    let path: String?
    var placeholder = "car.side.fill"

    var body: some View {
        AsyncImage(url: AppConfig.url(for: path)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: placeholder)
                        .font(.title2)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

/// Floating chat button with the unread badge.
struct ChatButton: View {
    let unreadCount: Int
    let action: () -> Void

    var body: some View {
        CircleIconButton(systemImage: "bubble.left", size: 60, accessibilityLabel: t("chat.messages"), action: action)
            .overlay(alignment: .topTrailing) {
                CountBadge(count: unreadCount)
                    .offset(x: 4, y: -4)
            }
            .accessibilityValue(unreadCount > 0 ? t("common.unread", count: unreadCount) : "")
    }
}

/// Placeholder for screens that aren't built yet.
struct ComingSoonView: View {
    let title: String
    var message = t("common.coming_soon")
    var systemImage = "hammer"

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            RacingStripes(count: 3, length: 0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accentRed)
                Text(title)
                    .displayTitle(20)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
    }
}

/// Little coloured label for a ride's status.
struct StatusChip: View {
    let status: RideStatus
    /// Shows "Timed out" instead of "Cancelled" for a ride the backend closed (`Ride.isTimedOut`).
    var isTimedOut = false
    /// Paid, but the backend hasn't confirmed it yet.
    var isConfirmingPayment = false

    var body: some View {
        Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var title: String {
        switch status {
        case .awaitingPayment: isConfirmingPayment ? t("ride.status.confirming_payment") : t("ride.status.awaiting_payment")
        case .requested: t("ride.status.requested")
        case .confirmed: t("ride.status.confirmed")
        case .inProgress: t("ride.status.in_progress")
        case .completed: t("ride.status.completed")
        case .declined: t("ride.status.declined")
        case .cancelled: isTimedOut ? t("ride.status.timed_out") : t("ride.status.cancelled")
        case .expired: t("ride.status.expired")
        }
    }

    private var color: Color { status.color }
}

extension RideStatus {
    var color: Color {
        switch self {
        case .confirmed, .completed: Theme.available
        case .inProgress: .yellow
        case .requested, .awaitingPayment: .orange
        case .declined, .cancelled, .expired: Theme.textSecondary
        }
    }

    var icon: String {
        switch self {
        case .awaitingPayment: "creditcard"
        case .requested: "hourglass"
        case .confirmed: "checkmark.seal.fill"
        case .inProgress: "flag.checkered"
        case .completed: "trophy.fill"
        case .declined, .cancelled: "xmark.circle.fill"
        case .expired: "clock.badge.xmark"
        }
    }
}

/// Coloured banner with an icon, a title and a line or two of explanation.
/// Used at the top of the ride sheets and for the paused state in Schedule.
struct StatusBanner: View {
    let icon: String
    let color: Color
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).stroke(color.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Five tappable stars for rating the other person after a ride.
struct StarRatingPicker: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 10) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    rating = star
                } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.title)
                        .foregroundStyle(star <= rating ? Theme.accentRed : Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t("reviews.stars", count: star))
                .accessibilityAddTraits(star == rating ? .isSelected : [])
            }
        }
    }
}

extension Decimal {
    /// "180 €" style price, formatted for the user's locale.
    func price(_ currency: String) -> String {
        formatted(.currency(code: currency).precision(.fractionLength(0...2)).locale(Localizer.shared.locale))
    }
}

/// Compact car card: photo, car name, a subtitle and an ⓘ button for the full car and driver details.
/// Used at the top of the booking and ride detail sheets.
struct CarSummaryCard: View {
    let photoPath: String?
    let title: String
    let subtitle: String
    let onInfo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            RemoteImage(path: photoPath)
                .frame(width: 56, height: 56)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 8)
            CircleIconButton(systemImage: "info", size: 40, accessibilityLabel: t("booking.car_info.accessibility"), action: onInfo)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

extension View {
    /// Keeps `isVisible` in sync with the on-screen keyboard. Used to hide bottom bars while typing,
    /// so they don't ride up with the keyboard and cover the field being edited.
    func trackKeyboard(_ isVisible: Binding<Bool>) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isVisible.wrappedValue = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isVisible.wrappedValue = false
        }
    }
}
