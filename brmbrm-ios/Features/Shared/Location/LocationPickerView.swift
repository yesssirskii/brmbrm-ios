import MapKit
import SwiftUI

/// Full-screen map with a pin in the middle: drag the map (or search) to choose a spot.
/// Used for pickup points, agreed meeting spots and destinations.
struct LocationPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: LocationPickerModel
    @FocusState private var searchFocused: Bool
    let title: String
    let onPick: (PickedLocation) -> Void
    private let startsEmpty: Bool

    init(title: String, initial: PickedLocation?, area: PickerArea? = nil, onPick: @escaping (PickedLocation) -> Void) {
        self.title = title
        self.onPick = onPick
        startsEmpty = initial == nil
        _model = State(initialValue: LocationPickerModel(initial: initial, area: area))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $model.camera) {
                    UserAnnotation()
                    if let area = model.area {
                        MapCircle(center: area.center, radius: Double(area.radiusKm) * 1000)
                            .foregroundStyle(Theme.accentRed.opacity(0.12))
                            .stroke(Theme.accentRed.opacity(0.6), lineWidth: 1.5)
                    }
                }
                .onMapCameraChange(frequency: .onEnd) { context in
                    model.mapMoved(to: context.region.center)
                }
                .overlay { centerPin }
                .ignoresSafeArea(.keyboard)
                .ignoresSafeArea(edges: .bottom)

                searchField
            }
            .safeAreaInset(edge: .bottom) { bottomCard }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
        .task {
            if startsEmpty && model.area == nil { await model.centerOnUser() }
        }
    }

    private var centerPin: some View {
        Image(systemName: "mappin")
            .font(.system(size: 40, weight: .bold))
            .foregroundStyle(Theme.accentRed)
            .shadow(radius: 4)
            .offset(y: -20) // the pin's tip, not its middle, marks the spot
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var searchField: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                TextField("", text: $model.query, prompt: Text(t("location_picker.search")).foregroundStyle(Theme.textSecondary))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searchFocused)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityLabel(t("common.clear"))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 46)

            if !model.suggestions.isEmpty {
                Divider()
                ForEach(model.suggestions, id: \.self) { suggestion in
                    Button {
                        searchFocused = false
                        Task { await model.select(suggestion) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title).font(.subheadline.weight(.semibold))
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 23))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.accentRed).font(.title2)
                if model.isResolvingAddress {
                    ProgressView()
                } else {
                    Text(model.address ?? t("location_picker.unknown_address"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button {
                    Task { await model.centerOnUser() }
                } label: {
                    Image(systemName: "location.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t("location_picker.my_location"))
            }
            if !model.isInsideArea {
                Text(t("location_picker.outside_area"))
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Button(t("location_picker.confirm")) {
                onPick(model.picked)
                dismiss()
            }
            .buttonStyle(.primary(isLoading: false))
            .disabled(model.isResolvingAddress || !model.isInsideArea)
            .opacity(model.isInsideArea ? 1 : 0.5)
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}
