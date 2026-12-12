import MapKit
import SwiftUI

/// A small, non-interactive map with a start and end pin and the driving route between them.
/// The route is only drawn here, on the phone; prices come from the backend's own calculation.
struct RouteMapView: View {
    let from: CLLocationCoordinate2D?
    let to: CLLocationCoordinate2D
    var height: CGFloat = 170

    @State private var route: MKRoute?
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, interactionModes: []) {
            if let from {
                Marker(t("route.pickup"), systemImage: "figure.wave", coordinate: from)
                    .tint(Theme.brandRed)
            }
            Marker(t("route.destination"), systemImage: "flag.checkered", coordinate: to)
                .tint(Theme.accentRed)
            if let route {
                MapPolyline(route.polyline)
                    .stroke(Theme.accentRed, lineWidth: 4)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .task(id: key) { await loadRoute() }
        .accessibilityHidden(true)
    }

    private var key: String { "\(from?.latitude ?? 0),\(from?.longitude ?? 0)→\(to.latitude),\(to.longitude)" }

    private func loadRoute() async {
        route = nil
        guard let from else {
            // Only the destination: show its neighbourhood rather than zooming into one street.
            position = .region(MKCoordinateRegion(center: to, latitudinalMeters: 6000, longitudinalMeters: 6000))
            return
        }
        position = .automatic
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        request.transportType = .automobile
        route = try? await MKDirections(request: request).calculate().routes.first
    }
}
