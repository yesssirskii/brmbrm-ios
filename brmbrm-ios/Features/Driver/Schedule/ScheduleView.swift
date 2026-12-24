import SwiftUI

/// Driver's "Schedule" tab, built like Explore: header, glowing pills, glow cards.
/// Tapping a day (or the time-off pill) zooms its editor out of the tapped element.
struct ScheduleView: View {
    @State private var model = ScheduleModel()
    @State private var editingDay: ScheduleModel.Day?
    @State private var addingTimeOff = false
    @State private var confirmPause = false
    @State private var deletingTimeOff: TimeOff?
    @State private var showChat = false
    @Namespace private var scheduleTransition

    private static let timeOffSourceID = "add-time-off"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HomeHeader()

                    HStack(spacing: 14) {
                        Button {
                            if model.isAcceptingRides {
                                confirmPause = true
                            } else {
                                Task { await model.setAcceptingRides(true) }
                            }
                        } label: {
                            FilterPill(systemImage: model.isAcceptingRides ? "checkmark.circle.fill" : "pause.circle.fill",
                                       title: model.isAcceptingRides ? t("schedule.accepting") : t("schedule.paused"),
                                       isSelected: model.isAcceptingRides)
                                .overlay(alignment: .trailing) {
                                    if model.isUpdatingAccepting {
                                        ProgressView().tint(.white).padding(.trailing, 14)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .disabled(model.profile == nil || model.isUpdatingAccepting)
                        // On the button itself, so on iOS 26 the pop-up points at it instead of the middle of the screen.
                        .confirmationDialog(t("schedule.pause_title"), isPresented: $confirmPause, titleVisibility: .visible) {
                            Button(t("schedule.pause"), role: .destructive) {
                                Task { await model.setAcceptingRides(false) }
                            }
                        } message: {
                            Text(t("schedule.pause_message"))
                        }

                        Button {
                            addingTimeOff = true
                        } label: {
                            FilterPill(systemImage: "calendar.badge.minus", title: t("schedule.time_off"), fillsWidth: false)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: Self.timeOffSourceID, in: scheduleTransition)
                    }

                    if !model.isAcceptingRides {
                        PausedBanner()
                    }

                    SectionTitle(title: t("schedule.weekly_hours"), subtitle: t("schedule.weekly_subtitle", ["total": model.weeklyTotal, "city": model.timeZoneCity]))
                    GlowCard { weekList }

                    SectionTitle(title: t("schedule.time_off"), subtitle: t("schedule.time_off_subtitle"))
                    GlowCard { timeOffList }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 90)
            }
            .background {
                ZStack(alignment: .top) {
                    Theme.background
                    RacingStripes(count: 4, lineWidth: 14, spacing: 36, startX: -0.15)
                }
                .ignoresSafeArea()
            }
            .overlay(alignment: .bottomTrailing) {
                ChatButton(unreadCount: model.unreadMessages) { showChat = true }
                    .padding(Theme.horizontalPadding)
            }
            .tracksHomePull()
            .refreshable { await model.load() }
            .task { await model.load() }
            .animation(.snappy, value: model.days)
            .animation(.snappy, value: model.timeOff)
            .animation(.snappy, value: model.isAcceptingRides)
            .sheet(item: $editingDay) { day in
                DayEditorView(day: day, timeZoneCity: model.timeZoneCity) { edited, extraDays in
                    try await model.save(edited, alsoApplyTo: extraDays)
                }
                .navigationTransition(.zoom(sourceID: day.key, in: scheduleTransition))
            }
            .sheet(isPresented: $addingTimeOff) {
                TimeOffEditorView { start, end, reason in
                    try await model.addTimeOff(startsAt: start, endsAt: end, reason: reason)
                }
                .navigationTransition(.zoom(sourceID: Self.timeOffSourceID, in: scheduleTransition))
            }
            .alert(t("common.something_wrong"), isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button(t("common.ok"), role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .sheet(isPresented: $showChat, onDismiss: { Task { await model.load() } }) {
                InboxView()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder
    private var weekList: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 160)
        case let .failed(message):
            ContentUnavailableView {
                Label(t("schedule.load_failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(t("common.try_again")) { Task { await model.load() } }
                    .buttonStyle(.primary)
                    .frame(width: 180)
            }
        case .loaded:
            LazyVStack(spacing: 6) {
                ForEach(model.days) { day in
                    Button {
                        editingDay = day
                    } label: {
                        DayRow(day: day)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: day.key, in: scheduleTransition)
                }
            }
        }
    }

    @ViewBuilder
    private var timeOffList: some View {
        if model.timeOff.isEmpty {
            HStack(spacing: 14) {
                Image(systemName: "sun.max.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 56, height: 56)
                    .background(Color.white.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("schedule.no_time_off"))
                        .font(.headline)
                    Text(t("schedule.no_time_off_message"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(.vertical, 6)
        } else {
            LazyVStack(spacing: 6) {
                ForEach(model.timeOff) { item in
                    TimeOffRow(item: item, timeZoneId: model.timeZoneId) {
                        deletingTimeOff = item
                    }
                    // On each row, so the pop-up points at the row being removed.
                    .confirmationDialog(t("schedule.remove_time_off_title"), isPresented: Binding(
                        get: { deletingTimeOff?.id == item.id },
                        set: { if !$0 { deletingTimeOff = nil } }
                    ), titleVisibility: .visible) {
                        Button(t("common.remove"), role: .destructive) {
                            Task { await model.deleteTimeOff(item) }
                        }
                    } message: {
                        Text(t("schedule.remove_time_off_message"))
                    }
                }
            }
        }
    }
}

/// One weekday, styled like the car rows: a round badge, the day, its hours and an arrow.
private struct DayRow: View {
    let day: ScheduleModel.Day

    var body: some View {
        HStack(spacing: 14) {
            Text(day.short)
                .font(.caption.weight(.heavy))
                .foregroundStyle(day.windows.isEmpty ? Theme.textSecondary : .white)
                .frame(width: 56, height: 56)
                .background(day.windows.isEmpty ? Color.white.opacity(0.08) : Theme.brandRed, in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(day.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(day.summary)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if !day.windows.isEmpty {
                Text(ScheduleModel.hours(day.totalMinutes))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Image(systemName: "arrow.right")
                .font(.title3)
                .foregroundStyle(.white)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One block of time off, with a remove button.
private struct TimeOffRow: View {
    let item: TimeOff
    let timeZoneId: String
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar.badge.minus")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(rangeText)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(item.reason?.isEmpty == false ? item.reason! : t("schedule.time_off"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accentRed)
                    .frame(width: 40, height: 40)
            }
            .glassEffect(.regular.interactive(), in: Circle())
            .accessibilityLabel(t("schedule.remove_time_off"))
        }
        .padding(.vertical, 6)
    }

    /// "Sat 1 Nov – Mon 3 Nov", or "Sat 1 Nov, 10:00–14:00" for part of a day. Shown in the driver's time zone.
    private var rangeText: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneId) ?? .current
        var day = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Localizer.shared.locale)
        var time = Date.FormatStyle.dateTime.hour().minute().locale(Localizer.shared.locale)
        day.timeZone = calendar.timeZone
        time.timeZone = calendar.timeZone

        let startsAtMidnight = calendar.startOfDay(for: item.startsAt) == item.startsAt
        let endsAtMidnight = calendar.startOfDay(for: item.endsAt) == item.endsAt
        if startsAtMidnight && endsAtMidnight {
            // Whole days: the end is midnight after the last day off.
            let lastDay = calendar.date(byAdding: .day, value: -1, to: item.endsAt) ?? item.endsAt
            return calendar.isDate(item.startsAt, inSameDayAs: lastDay)
                ? item.startsAt.formatted(day)
                : "\(item.startsAt.formatted(day)) – \(lastDay.formatted(day))"
        }
        if calendar.isDate(item.startsAt, inSameDayAs: item.endsAt) {
            return "\(item.startsAt.formatted(day)), \(item.startsAt.formatted(time))–\(item.endsAt.formatted(time))"
        }
        return "\(item.startsAt.formatted(day)) \(item.startsAt.formatted(time)) – \(item.endsAt.formatted(day)) \(item.endsAt.formatted(time))"
    }
}

private struct PausedBanner: View {
    var body: some View {
        StatusBanner(
            icon: "pause.circle.fill", color: .orange, title: t("schedule.paused_title"),
            message: t("schedule.paused_message"))
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

#Preview {
    ScheduleView()
        .environment(SessionStore())
        .preferredColorScheme(.dark)
}
