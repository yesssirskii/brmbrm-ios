import SwiftUI

/// Rider home: nearby cars, closest first.
/// Admins never book rides, so for them this is the "Drivers" tab: just every car on the platform.
struct ExploreView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = ExploreModel()
    /// What admins see instead of the nearby cars.
    @State private var allCars = AllCarsModel()
    @State private var showChat = false
    @State private var choosingPlace = false
    /// The car whose booking sheet is open.
    @State private var selectedCar: NearbyCar?
    /// Ties each car row to its booking sheet, so the sheet zooms out of the row it was opened from.
    @Namespace private var rideTransition

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HomeHeader()

                    if isAdmin {
                        AllCarsSection(model: allCars)
                    } else {
                        riderContent
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 90) // room for the chat button
            }
            .background {
                ZStack(alignment: .top) {
                    Theme.background
                    RacingStripes(count: 4, lineWidth: 14, spacing: 36, startX: -0.15)
                }
                .ignoresSafeArea()
            }
            .overlay(alignment: .bottomTrailing) {
                // Chats belong to rides, and admins don't have any.
                if !isAdmin {
                    ChatButton(unreadCount: model.unreadMessages) { showChat = true }
                        .padding(Theme.horizontalPadding)
                }
            }
            .tracksHomePull()
            .refreshable {
                if isAdmin { await allCars.load() } else { await model.load() }
            }
            // Admins never need the rider's location, so don't ask for it.
            .task(id: isAdmin) {
                if isAdmin { await allCars.load() } else { await model.loadIfNeeded() }
            }
            .onChange(of: model.radiusKm) {
                Task { await model.load() }
            }
            // Coming back from Settings with location turned on.
            .onChange(of: scenePhase) {
                if scenePhase == .active, model.state == .locationOff {
                    Task { await model.load() }
                }
            }
            .sheet(item: $selectedCar, onDismiss: { Task { await model.load() } }) { item in
                NewRideView(car: item, needsPickupPin: model.place != nil)
                    .navigationTransition(.zoom(sourceID: item.id, in: rideTransition))
            }
            .sheet(isPresented: $choosingPlace) {
                LocationPickerView(title: t("explore.choose_place_title"), initial: model.pickerStart) { picked in
                    Task { await model.search(around: picked) }
                }
            }
            .sheet(isPresented: $showChat, onDismiss: { Task { await model.loadUnreadCount() } }) {
                InboxView()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var isAdmin: Bool { session.me?.user.role == .admin }

    /// Location and sort pills, then the nearby cars.
    @ViewBuilder
    private var riderContent: some View {
                    HStack(spacing: 14) {
                        Menu {
                            Section {
                                Button(t("explore.my_location"), systemImage: model.place == nil ? "checkmark" : "location") {
                                    Task { await model.searchAroundPhone() }
                                }
                                Button(t("explore.choose_place"), systemImage: model.place == nil ? "mappin.and.ellipse" : "checkmark") {
                                    choosingPlace = true
                                }
                            }
                            Section(t("explore.radius")) {
                                Picker(t("explore.radius"), selection: $model.radiusKm) {
                                    ForEach(ExploreModel.radiusOptions, id: \.self) { Text("\($0) km") }
                                }
                            }
                        } label: {
                            FilterPill(systemImage: "map", title: model.locationLabel)
                        }
                        Menu {
                            Picker(t("explore.sort_by"), selection: $model.sort) {
                                ForEach(ExploreModel.SortOption.allCases) { option in
                                    Label(option.title, systemImage: option.systemImage).tag(option)
                                }
                            }
                        } label: {
                            FilterPill(systemImage: model.sort.systemImage, title: model.sort.title, fillsWidth: false)
                        }
                    }

                    SectionTitle(title: t("explore.title"), subtitle: t("explore.subtitle"))

                    GlowCard {
                        carList
                    }
    }

    @ViewBuilder
    private var carList: some View {
        switch model.state {
        case .idle, .loading:
            VStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { _ in
                    CarRow(item: .placeholder)
                }
            }
            .redacted(reason: .placeholder)
        case let .failed(message):
            ContentUnavailableView {
                Label(t("explore.load_failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(t("common.try_again")) { Task { await model.load() } }
                    .buttonStyle(.primary)
                    .frame(width: 180)
            }
        case .locationOff:
            ContentUnavailableView {
                Label(t("explore.location_off"), systemImage: "location.slash")
            } description: {
                Text(t("explore.location_off_message"))
            } actions: {
                Button(t("common.open_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.primary)
                .frame(width: 180)
                choosePlaceButton
            }
        case .locationUnavailable:
            ContentUnavailableView {
                Label(t("explore.location_unavailable"), systemImage: "location.magnifyingglass")
            } description: {
                Text(t("explore.location_unavailable_message"))
            } actions: {
                Button(t("common.try_again")) { Task { await model.load() } }
                    .buttonStyle(.primary)
                    .frame(width: 180)
                choosePlaceButton
            }
        case .loaded where model.cars.isEmpty:
            ContentUnavailableView {
                Label(t("explore.empty"), systemImage: "car.side")
            } description: {
                Text(t("explore.empty_message"))
            } actions: {
                choosePlaceButton
            }
        case .loaded:
            LazyVStack(spacing: 6) {
                ForEach(model.cars) { item in
                    Button {
                        selectedCar = item
                    } label: {
                        CarRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: item.id, in: rideTransition)
                }
            }
        }
    }

    private var choosePlaceButton: some View {
        Button(t("explore.choose_place")) { choosingPlace = true }
            .buttonStyle(.secondary)
            .frame(width: 180)
    }
}

#Preview {
    ExploreView()
        .environment(SessionStore())
        .preferredColorScheme(.dark)
}
