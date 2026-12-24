import SwiftUI

/// "NEW RIDE": pick a day, duration and start time, choose where to meet, and send the request.
/// Opens from the car's row in Explore with a zoom transition.
struct NewRideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.selectRiderTab) private var selectRiderTab
    @State private var model: NewRideModel
    @State private var showDetails = false
    @State private var keyboardVisible = false
    @State private var picking: PickerTarget?
    @Environment(\.dynamicTypeSize) private var textSize

    /// Which pin the map picker is choosing.
    private enum PickerTarget: String, Identifiable {
        case meeting, destination
        var id: String { rawValue }
    }

    init(car: NearbyCar, needsPickupPin: Bool = false) {
        _model = State(initialValue: NewRideModel(car: car, needsPickupPin: needsPickupPin))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let ride = model.createdRide {
                    RequestSentView(ride: ride, timeZone: model.timeZone, onDone: { dismiss() }, onViewRides: {
                        dismiss()
                        selectRiderTab(.myRides)
                    })
                } else {
                    form
                }
            }
            .background { RedGlow().ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.createdRide == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseButton { dismiss() }
                    }
                    ToolbarItem(placement: .principal) {
                        Text(t("booking.new.title")).displayTitle(18)
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(t("common.done")) {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        }
                    }
                }
            }
        }
        .task { await model.loadSchedule() }
        .task(id: model.createdRide?.status) { await model.keepConfirmingPayment() }
        .sheet(isPresented: $showDetails) {
            CarInfoSheet(carID: model.car.car.id, driverID: model.car.driver.id)
        }
        .sheet(item: $picking) { target in
            switch target {
            case .meeting:
                LocationPickerView(
                    title: model.meetingPoint == .driverComesToRider ? t("booking.new.pickup_title") : t("booking.new.spot_title"),
                    initial: model.meetingLocation,
                    area: model.meetingPoint == .driverComesToRider ? model.pickupArea : nil) { model.meetingLocation = $0 }
            case .destination:
                LocationPickerView(title: t("booking.new.destination_title"), initial: model.destination) { model.destination = $0 }
            }
        }
    }

    // MARK: Form

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                carSummary

                if model.offersDestination {
                    Picker(t("booking.new.ride_type"), selection: $model.rideType) {
                        ForEach(RideType.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } else {
                    Label(t("booking.new.joyrides_only"), systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }

                if model.rideType == .destination {
                    BookingSection(t("booking.new.route")) {
                        routeSection
                    }
                } else {
                    BookingSection(t("ride.meeting_point")) {
                        meetingPointOptions
                    }
                }

                BookingSection(t("booking.new.date_time")) {
                    VStack(alignment: .leading, spacing: 18) {
                        dayStrip
                        if model.rideType == .joyride {
                            durationPicker
                        } else if let quote = model.quote {
                            Label(t("booking.new.length_from_route", ["duration": durationLabel(quote.durationMinutes)]), systemImage: "clock")
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        slotGrid
                    }
                }

                BookingSection(t("booking.new.note")) {
                    TextField("", text: $model.note, prompt: Text(t("booking.new.note_prompt", ["driver": model.car.driver.firstName])).foregroundStyle(Theme.textSecondary), axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        // Hidden while typing the note, so it doesn't ride up with the keyboard and cover the field.
        .safeAreaInset(edge: .bottom) {
            if !keyboardVisible { bottomBar }
        }
        .trackKeyboard($keyboardVisible)
        // Reloads the free times whenever the day or duration changes, and cancels the previous load.
        .task(id: model.slotsQuery) { await model.loadSlots() }
        .task(id: model.quoteRequest) { await model.loadQuote() }
        .animation(.snappy, value: model.selectedSlot)
        .animation(.snappy, value: model.meetingPoint)
        .animation(.snappy, value: model.rideType)
        .animation(.snappy, value: model.quote)
    }

    /// Compact car summary with the button that opens the full car and driver details.
    private var carSummary: some View {
        CarSummaryCard(
            photoPath: model.car.car.photoUrl ?? model.car.driver.avatarUrl,
            title: model.car.car.name,
            subtitle: "\(model.car.driver.displayName) · \(model.car.driver.ratingText)",
            onInfo: { showDetails = true })
    }

    private var dayStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.days, id: \.self) { day in
                    let isWorking = model.isWorkingDay(day)
                    Button {
                        model.selectedDay = day
                    } label: {
                        VStack(spacing: 4) {
                            Text(model.format(day, .dateTime.weekday(.abbreviated)))
                                .font(.caption.weight(.semibold))
                            Text(model.format(day, .dateTime.day()))
                                .font(.title3.weight(.bold))
                        }
                        .padding(.horizontal, 4)
                        .frame(minWidth: 52, minHeight: 64)
                        .background(day == model.selectedDay ? Theme.brandRed : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 16))
                        .opacity(isWorking ? 1 : 0.35)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isWorking)
                    .accessibilityLabel(model.format(day, .dateTime.weekday(.wide).day().month(.wide)))
                    .accessibilityAddTraits(day == model.selectedDay ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var durationPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(NewRideModel.durations, id: \.self) { minutes in
                    Button(durationLabel(minutes)) { model.duration = minutes }
                        .buttonStyle(ChipStyle(isSelected: model.duration == minutes))
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var slotGrid: some View {
        switch model.slotsState {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 60)
        case let .failed(message):
            VStack(spacing: 10) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                Button(t("common.try_again")) { Task { await model.loadSlots() } }
                    .buttonStyle(ChipStyle(isSelected: false))
            }
            .frame(maxWidth: .infinity)
        case .needsRoute:
            Text(t("booking.new.pick_route_first"))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        case .loaded where model.slots.isEmpty:
            Text(t("booking.new.no_slots"))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        case .loaded:
            LazyVGrid(columns: ChipStyle.gridColumns(textSize, minimum: 76), spacing: 8) {
                ForEach(model.slots) { slot in
                    Button(model.format(slot.startsAt, .dateTime.hour().minute())) {
                        model.selectedSlot = slot
                    }
                    .buttonStyle(ChipStyle(isSelected: model.selectedSlot == slot, fillsWidth: true))
                }
            }
        }
    }

    private var meetingPointOptions: some View {
        let driver = model.car.driver.firstName
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(model.meetingOptions, id: \.self) { option in
                Button {
                    model.meetingPoint = option
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: model.meetingPoint == option ? "largecircle.fill.circle" : "circle")
                            .font(.title3)
                            .foregroundStyle(model.meetingPoint == option ? Theme.accentRed : Theme.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.riderTitle(driver: driver))
                                .font(.body.weight(.semibold))
                            Text(option.riderSubtitle(driver: driver))
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.meetingPoint == option ? .isSelected : [])
            }

            if model.meetingPoint != .riderComesToDriver {
                pinButton(
                    location: model.meetingLocation,
                    placeholder: model.meetingPoint == .driverComesToRider ? t("booking.new.pickup_pin_placeholder") : t("booking.new.spot_pin_placeholder"),
                    systemImage: "mappin.and.ellipse") { picking = .meeting }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Destination ride: where to start, where to go, and the price for it.
    private var routeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            meetingPointOptions

            VStack(alignment: .leading, spacing: 6) {
                Text(t("booking.new.destination")).font(.subheadline.weight(.semibold))
                pinButton(location: model.destination, placeholder: t("booking.new.destination_placeholder"),
                          systemImage: "flag.checkered") { picking = .destination }
            }

            if let destination = model.destination {
                RouteMapView(from: model.routeStart, to: destination.coordinate)
            }

            quoteSummary
        }
    }

    @ViewBuilder
    private var quoteSummary: some View {
        switch model.quoteState {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case let .failed(message):
            Text(message)
                .font(.footnote)
                .foregroundStyle(.orange)
        case .idle:
            if let quote = model.quote {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(t("booking.new.distance", ["km": quote.distanceKm.formatted(.number.precision(.fractionLength(1)).locale(Localizer.shared.locale))]), systemImage: "road.lanes")
                        Spacer()
                        Label(durationLabel(quote.travelMinutes), systemImage: "clock")
                    }
                    .font(.subheadline)
                    HStack {
                        Text(t("booking.new.per_km", ["price": quote.pricePerKm.price(quote.currency)]))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(quote.price.price(quote.currency)).font(.title3.weight(.bold))
                    }
                    .font(.subheadline)
                }
            } else if model.destination == nil || (model.meetingPoint == .driverComesToRider && model.meetingLocation == nil) {
                Text(model.meetingPoint == .driverComesToRider ? t("booking.new.route_hint") : t("booking.new.route_hint_destination"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// A row that shows the chosen spot (or a placeholder) and opens the map picker.
    private func pinButton(location: PickedLocation?, placeholder: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage).foregroundStyle(Theme.accentRed)
                Text(location.map { $0.address ?? t("booking.new.pin_dropped") } ?? placeholder)
                    .foregroundStyle(location == nil ? Theme.textSecondary : .white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "map").foregroundStyle(Theme.textSecondary)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 23))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let slot = model.selectedSlot {
                HStack {
                    Text("\(model.format(slot.startsAt, .dateTime.weekday(.abbreviated).day().month(.abbreviated))), \(model.format(slot.startsAt, .dateTime.hour().minute()))–\(model.format(slot.endsAt, .dateTime.hour().minute()))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let price = model.totalPrice {
                        Text(price.price(model.car.car.currency))
                            .font(.headline)
                    }
                }
                .transition(.opacity)
            }

            if let deadline = model.refundDeadline {
                // The cancellation rule, before the rider commits to anything.
                Label(t("booking.new.cancellation_policy", [
                    "time": model.format(deadline, .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()),
                    "hours": model.freeCancellationHours,
                ]), systemImage: "arrow.uturn.backward.circle")
                    // Never cut short: it's the rule the rider agrees to.
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .transition(.opacity)
            }

            FormError(message: model.errorMessage)

            Button(model.selectedSlot == nil || model.totalPrice == nil
                   ? t("booking.new.pick_time")
                   : t("booking.new.request", ["price": (model.totalPrice ?? 0).price(model.car.car.currency)])) {
                Task { await model.requestRide() }
            }
            .buttonStyle(.primary(isLoading: model.isSubmitting))
            .disabled(!model.canSubmit)
            .opacity(model.canSubmit ? 1 : 0.5)

            Text(t("booking.new.charge_note", ["driver": model.car.driver.firstName]))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}

/// Section with a display-font title and a grey card, like "CHOOSE DATE & TIME" in the design.
struct BookingSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .displayTitle(15)
                .accessibilityAddTraits(.isHeader)
            content
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }
}

/// Small selectable capsule: durations and start times.
struct ChipStyle: ButtonStyle {
    let isSelected: Bool
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            // Chips that size to their text never wrap; ones that share a row shrink their padding instead.
            .fixedSize(horizontal: !fillsWidth, vertical: false)
            .padding(.horizontal, fillsWidth ? 4 : 14)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 38)
            .background(isSelected ? Theme.brandRed : Color.white.opacity(0.08), in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Columns for a grid of chips: wider at the accessibility text sizes, so times aren't cut to "10…".
    static func gridColumns(_ textSize: DynamicTypeSize, minimum: CGFloat) -> [GridItem] {
        [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? minimum * 2 : minimum), spacing: 8)]
    }
}
