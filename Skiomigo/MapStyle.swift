import MapKit
import SwiftUI

/// Habillage hivernal du relief : on retire les couleurs d'été puis on éclaircit, ce qui
/// garde l'ombrage des pentes. Il ne reflète pas l'enneigement réel.
final class SnowLayer: MKPolygon {
    /// Premier passage : désaturation. Second : éclaircissement bleuté.
    private(set) var whitening = false

    static func around(_ center: CLLocationCoordinate2D) -> [SnowLayer] {
        let (lat, lon) = (center.latitude, center.longitude)
        let corners = [(-0.6, -0.9), (-0.6, 0.9), (0.6, 0.9), (0.6, -0.9)]
            .map { CLLocationCoordinate2D(latitude: lat + $0.0, longitude: lon + $0.1) }
        return [false, true].map { whitening in
            let layer = SnowLayer(coordinates: corners, count: corners.count)
            layer.whitening = whitening
            return layer
        }
    }

    var renderer: MKOverlayRenderer {
        let renderer = MKPolygonRenderer(polygon: self)
        renderer.blendMode = whitening ? .screen : .color
        renderer.fillColor = whitening
            ? UIColor(red: 0.80, green: 0.84, blue: 0.90, alpha: 0.55)
            : UIColor(red: 0.62, green: 0.70, blue: 0.82, alpha: 1)
        return renderer
    }
}

extension MKMapView {
    /// Relief réaliste, habillé ou non en hiver.
    func applyStyle(snow: Bool, around center: CLLocationCoordinate2D?) {
        let configuration = MKStandardMapConfiguration(elevationStyle: .realistic)
        configuration.pointOfInterestFilter = .excludingAll
        preferredConfiguration = configuration
        removeOverlays(overlays.filter { $0 is SnowLayer })
        if snow, let center {
            // Tout en dessous : les pistes et la trace restent bien visibles.
            for (index, layer) in SnowLayer.around(center).enumerated() {
                insertOverlay(layer, at: index, level: .aboveRoads)
            }
        }
    }
}

/// Boutons relief 3D et neige posés sur la carte.
struct MapStyleButtons: View {
    @Binding var threeD: Bool
    @Binding var snow: Bool

    var body: some View {
        VStack(spacing: 10) {
            button("Relief en 3D", "view.3d", on: threeD) { threeD.toggle() }
            button("Carte enneigée", "snowflake", on: snow) { snow.toggle() }
        }
        .padding(.leading, 12)
    }

    private func button(_ title: LocalizedStringKey, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: icon, action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 44, height: 44)
            .foregroundStyle(on ? Alpine.lime : Theme.accent)
            .background(on ? AnyShapeStyle(Alpine.pine) : AnyShapeStyle(.regularMaterial), in: .rect(cornerRadius: 10))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
