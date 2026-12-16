import SwiftUI

/// "Notifications": ride updates, car approvals and reviews, newest first. Opened from the bell in the
/// home header. Tapping a ride notification zooms that ride's details out of the row.
struct NotificationsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NotificationBadge.self) private var badge: NotificationBadge?
    @Environment(\.dismiss) private var dismiss
    @State private var model = NotificationsModel()
    @State private var openedRide: OpenedRide?
    @State private var confirmClear = false
    @Namespace private var rideTransition

    /// A ride opened from a notification. The notification's id is the zoom source.
    private struct OpenedRide: Identifiable {
        let ride: Ride
        let id: AppNotification.ID
    }

    private var isDriver: Bool { session.me?.user.role == .joyDriver }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SectionTitle(title: t("notifications.title"), subtitle: subtitle)
                    GlowCard {
                        content
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .background { RedGlow().ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !model.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(t("notifications.clear")) { confirmClear = true }
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
            .refreshable { await model.load() }
            .task { await model.load() }
            .alert(t("notifications.clear_confirm_title"), isPresented: $confirmClear) {
                Button(t("common.cancel"), role: .cancel) {}
                Button(t("notifications.clear"), role: .destructive) {
                    Task {
                        await model.clearAll()
                        await badge?.refresh()
                    }
                }
            } message: {
                Text(t("notifications.clear_confirm_message"))
            }
            .animation(.snappy, value: model.items)
            .alert(t("common.something_wrong"), isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } })
            ) {
                Button(t("common.ok"), role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .sheet(item: $openedRide, onDismiss: {
                Task {
                    await model.load()
                    await badge?.refresh()
                }
            }) { opened in
                Group {
                    if isDriver {
                        DriverRideDetailView(ride: opened.ride)
                    } else {
                        RideDetailView(ride: opened.ride)
                    }
                }
                .navigationTransition(.zoom(sourceID: opened.id, in: rideTransition))
            }
        }
    }

    private var subtitle: String {
        guard model.state == .loaded else { return " " }
        let unread = model.items.filter { !$0.isRead }.count
        return unread == 0 ? t("notifications.caught_up") : t("common.unread", count: unread)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 160)
        case let .failed(message):
            ContentUnavailableView {
                Label(t("notifications.load_failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(t("common.try_again")) { Task { await model.load() } }
                    .buttonStyle(.primary)
                    .frame(width: 180)
            }
        case .loaded where model.items.isEmpty:
            ContentUnavailableView(
                t("notifications.empty"),
                systemImage: "bell",
                description: Text(isDriver
                    ? t("notifications.empty_driver")
                    : t("notifications.empty_rider")))
        case .loaded:
            LazyVStack(spacing: 6) {
                ForEach(model.items) { notification in
                    Button {
                        Task {
                            if let ride = await model.open(notification) {
                                openedRide = OpenedRide(ride: ride, id: notification.id)
                            }
                            await badge?.refresh()
                        }
                    } label: {
                        NotificationRow(notification: notification, isOpening: model.openingID == notification.id)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: notification.id, in: rideTransition)
                    .onAppear {
                        if notification.id == model.items.last?.id {
                            Task { await model.loadMore() }
                        }
                    }
                }
                if model.isLoadingMore {
                    ProgressView()
                        .padding(.vertical, 8)
                }
            }
        }
    }
}

/// One notification: an icon for what happened, the text, and when.
private struct NotificationRow: View {
    let notification: AppNotification
    let isOpening: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: notification.type.icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(notification.type.color)
                .frame(width: 48, height: 48)
                .background(notification.type.color.opacity(0.15), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(notification.title)
                        .font(.headline)
                        .foregroundStyle(notification.isRead ? Theme.textSecondary : .white)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(timeText)
                        .font(.caption)
                        .foregroundStyle(notification.isRead ? Theme.textSecondary : Theme.accentRed)
                }
                HStack(alignment: .top) {
                    Text(notification.body)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                    Spacer(minLength: 8)
                    if isOpening {
                        ProgressView()
                    } else if !notification.isRead {
                        Circle()
                            .fill(Theme.accentRed)
                            .frame(width: 10, height: 10)
                            .padding(.top, 5)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(notification.isRead ? "" : t("notifications.unread"))
    }

    private var timeText: String {
        let date = notification.createdAt
        if Calendar.current.isDateInToday(date) { return date.localized(date: .omitted, time: .shortened) }
        if Calendar.current.isDateInYesterday(date) { return t("common.yesterday") }
        return date.localized(.dateTime.day().month(.abbreviated))
    }
}

private extension NotificationKind {
    var icon: String {
        switch self {
        case .rideRequested: "tray.and.arrow.down.fill"
        case .rideRequestReminder: "hourglass"
        case .rideConfirmed: "checkmark.seal.fill"
        case .rideDeclined, .rideCancelled: "xmark.circle.fill"
        case .rideExpired: "clock.badge.xmark"
        case .rideStarted: "flag.checkered"
        case .rideCompleted: "trophy.fill"
        case .meetingPointUpdated: "mappin.and.ellipse"
        case .carApproved: "car.fill"
        case .carRejected: "exclamationmark.triangle.fill"
        case .newReview: "star.fill"
        case .payoutSent: "eurosign.circle.fill"
        case .payoutSetupNeeded: "building.columns.fill"
        case .unknown: "bell.fill"
        }
    }

    var color: Color {
        switch self {
        case .rideConfirmed, .rideCompleted, .carApproved, .payoutSent: Theme.available
        case .rideRequested, .rideRequestReminder, .carRejected, .payoutSetupNeeded: .orange
        case .rideStarted, .newReview: .yellow
        case .meetingPointUpdated, .unknown: Theme.accentRed
        case .rideDeclined, .rideCancelled, .rideExpired: Theme.textSecondary
        }
    }
}

#Preview {
    NotificationsView()
        .environment(SessionStore())
        .preferredColorScheme(.dark)
}
