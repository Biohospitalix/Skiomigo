import MapKit
import SwiftUI

/// Carte avec les pistes d'une station et, éventuellement, une trace enregistrée.
/// MKMultiPolyline reste fluide avec les grands domaines (plus de 1 000 pistes).
struct PisteMapView: UIViewRepresentable {
    var map: ResortMap?
    var mapID: String = ""
    var exploration: Exploration?
    var track: [TrackPoint] = []
    var showsUser = true
    /// Position sur laquelle zoomer et se centrer (le skieur dans la station).
    var focus: CLLocationCoordinate2D?
    /// Changer cette valeur recentre la carte.
    var recenter = 0
    var threeD = false
    var snow = false
    var highlight: Piste?
    var frameSelection = 0
    var onTap: ((CLLocationCoordinate2D, Double) -> Void)?

    final class Overlay: MKMultiPolyline {
        var color: UIColor = .systemGray
        var width: CGFloat = 3
        var dashed = false
    }

    /// Cadrer une carte sans dimensions l'envoie au milieu de l'océan : on attend sa mise en page.
    class SizedMapView: MKMapView {
        var whenSized: (() -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bounds.isEmpty, let action = whenSized else { return }
            whenSized = nil
            action()
        }
    }

    final class SelectedLine: MKPolyline {}
    final class TrackLine: MKPolyline {}

    final class NameLabel: NSObject, MKAnnotation {
        let name: String
        let color: UIColor
        let coordinate: CLLocationCoordinate2D

        init(_ name: String, color: UIColor, at coordinate: CLLocationCoordinate2D) {
            (self.name, self.color, self.coordinate) = (name, color, coordinate)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // La carte peut recevoir ses données avant la première mise en page.
    final class ResortMapView: SizedMapView {
        var padding = UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        var pendingSelection = false
        /// Inclinaison à rendre après le cadrage, qui la remet à plat.
        var pendingPitch: CGFloat?
        var pendingBounds: MKMapRect? { didSet { setNeedsLayout() } }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 80, bounds.height > 80, let rect = pendingBounds else { return }
            pendingBounds = nil
            let pad = min(0.23 * bounds.height, 190)
            let insets = pendingSelection ? UIEdgeInsets(top: pad, left: 48, bottom: pad + 36, right: 48) : padding
            pendingSelection = false
            setVisibleMapRect(rect, edgePadding: insets, animated: false)
            if let pitch = pendingPitch, let camera = camera.copy() as? MKMapCamera {
                pendingPitch = nil
                camera.pitch = pitch
                setCamera(camera, animated: false)
            }
        }
    }

    func makeUIView(context: Context) -> SizedMapView {
        let view = ResortMapView()
        view.delegate = context.coordinator
        view.applyStyle(snow: false, around: nil)
        view.showsUserLocation = showsUser
        view.showsCompass = true
        view.showsScale = true
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped)))
        if showsUser {
            let button = MKUserTrackingButton(mapView: view)
            button.backgroundColor = .systemBackground
            button.layer.cornerRadius = 10
            button.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(button)
            NSLayoutConstraint.activate([
                button.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
                button.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            ])
        }
        return view
    }

    func updateUIView(_ view: SizedMapView, context: Context) {
        let coordinator = context.coordinator
        guard !view.bounds.isEmpty else {
            view.whenSized = { [weak view] in if let view { update(view, coordinator) } }
            return
        }
        view.whenSized = nil
        update(view, coordinator)
    }

    private func update(_ view: MKMapView, _ coordinator: Coordinator) {
        coordinator.onTap = onTap

        if coordinator.mapID != mapID || coordinator.recenter != recenter {
            coordinator.mapID = mapID
            coordinator.recenter = recenter
            view.setUserTrackingMode(.none, animated: false)
            coordinator.focused = false
            coordinator.runs = map?.runs ?? []
            coordinator.lifts = exploration == nil ? map?.lifts ?? [] : []
            view.removeAnnotations(view.annotations.filter { $0 is NameLabel })
            view.removeOverlays(view.overlays.filter { $0 is Overlay })
            if let map {
                let overlays = Self.makeOverlays(map, exploration: exploration)
                view.addOverlays(overlays, level: .aboveRoads)
                if track.isEmpty, let first = overlays.first {
                    let rect = overlays.reduce(first.boundingMapRect) { $0.union($1.boundingMapRect) }
                    if let plan = view as? ResortMapView {
                        if exploration == nil {
                            plan.padding = .init(top: 60, left: 30, bottom: 60, right: 30)
                        }
                        plan.pendingSelection = false
                        plan.pendingBounds = rect
                    }
                }
            }
        }

        if let focus, !coordinator.focused {
            (view as? ResortMapView)?.pendingBounds = nil
            coordinator.focused = true
            view.setRegion(MKCoordinateRegion(center: focus, latitudinalMeters: 1800, longitudinalMeters: 1800), animated: false)
            view.userTrackingMode = .follow
        }

        // Après le cadrage : la neige est centrée sur la station, et l'inclinaison conservée.
        if coordinator.style != "\(snow) \(mapID)" {
            coordinator.style = "\(snow) \(mapID)"
            let center = map?.runs.first?.coordinates.first
                ?? track.first.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            view.applyStyle(snow: snow, around: center)
            coordinator.tilted = nil
        }
        if coordinator.tilted != threeD {
            coordinator.tilted = threeD
            if let camera = view.camera.copy() as? MKMapCamera {
                camera.pitch = threeD ? 65 : 0
                view.setCamera(camera, animated: true)
            }
        }

        if coordinator.selected != highlight?.c {
            coordinator.selected = highlight?.c
            view.removeOverlays(view.overlays.filter { $0 is SelectedLine })
            if let coords = highlight?.coordinates, coords.count > 1 {
                view.addOverlay(SelectedLine(coordinates: coords, count: coords.count), level: .aboveRoads)
            }
        }
        if coordinator.frameSelection != frameSelection {
            coordinator.frameSelection = frameSelection
            if let coords = highlight?.coordinates, coords.count > 1 {
                let box = MKPolyline(coordinates: coords, count: coords.count).boundingMapRect
                view.setUserTrackingMode(.none, animated: false)
                if let plan = view as? ResortMapView {
                    plan.pendingSelection = true
                    plan.pendingBounds = box.insetBy(dx: -100, dy: -100)
                }
            }
        }
        // Tronçons de 128 points. À chaque relevé, seul le dernier tronçon change.
        if coordinator.trackStart != track.first?.time || track.count < coordinator.trackCount {
            view.removeOverlays(view.overlays.filter { $0 is TrackLine })
            coordinator.trackStart = track.first?.time
            coordinator.trackCount = 0
            coordinator.partial = []
        }
        if coordinator.trackCount != track.count, track.count > 1 {
            let initial = coordinator.trackCount == 0
            view.removeOverlays(coordinator.partial)
            coordinator.partial = []
            let from = max(0, coordinator.trackCount - 1) / 128 * 128
            coordinator.trackCount = track.count
            var bounds = MKMapRect.null
            for i in stride(from: from, to: track.count - 1, by: 128) {
                let end = min(i + 128, track.count - 1)
                var start = i
                for j in (i+1)...end {
                    let gap = track[j].time.timeIntervalSince(track[j-1].time) > 30
                    if gap || j == end {
                        let last = gap ? j - 1 : j
                        if last > start {
                            let points = track[start...last].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                            let line = TrackLine(coordinates: points, count: points.count)
                            view.addOverlay(line, level: .aboveLabels)
                            bounds = bounds.union(line.boundingMapRect)
                            if end - i < 128 { coordinator.partial.append(line) }
                        }
                        start = j
                    }
                }
            }
            if initial && !bounds.isNull, threeD, let plan = view as? ResortMapView {
                // La piste choisie au milieu de ses voisines, pas seule à l'écran.
                let wide = max(bounds.width, bounds.height) * 0.7
                plan.pendingPitch = 62
                plan.pendingBounds = bounds.insetBy(dx: -wide, dy: -wide)
            } else if initial && !bounds.isNull {
                view.setVisibleMapRect(bounds, edgePadding: .init(top: 40, left: 40, bottom: 40, right: 40), animated: false)
            }
        }
    }

    static func makeOverlays(_ map: ResortMap, exploration: Exploration? = nil) -> [Overlay] {
        func overlay(_ pistes: [Piste], color: UIColor, width: CGFloat, dashed: Bool = false) -> Overlay? {
            guard !pistes.isEmpty else { return nil }
            let lines = pistes.map { piste in
                let coordinates = piste.coordinates
                return MKPolyline(coordinates: coordinates, count: coordinates.count)
            }
            let result = Overlay(lines)
            (result.color, result.width, result.dashed) = (color, width, dashed)
            return result
        }
        if let exploration {
            let status = Dictionary(uniqueKeysWithValues: exploration.trails.map { ($0.key, $0.status) })
            var layers = [Overlay]()
            for lift in [true, false] {
                let groups = Dictionary(grouping: lift ? map.lifts : map.runs) {
                    status[TrailKey($0.n, lift: lift)] ?? .unknown
                }
                if let grey = overlay(groups[.unknown] ?? [], color: .systemGray, width: lift ? 1 : 2) {
                    layers.append(grey)
                }
                for state in [Exploration.Status.partial, .complete] {
                    let colors = Dictionary(grouping: groups[state] ?? []) { lift ? .other : Difficulty($0.d) }
                    for (difficulty, pistes) in colors {
                        if let line = overlay(pistes, color: lift ? .systemPurple : difficulty.color,
                                              width: lift ? 2 : 4, dashed: state == .partial) {
                            layers.append(line)
                        }
                    }
                }
            }
            return layers
        }
        let runs = Dictionary(grouping: map.runs) { Difficulty($0.d) }
        var overlays = Difficulty.allCases.compactMap { overlay(runs[$0] ?? [], color: $0.color, width: 3) }
        if let lifts = overlay(map.lifts, color: .darkGray, width: 2, dashed: true) { overlays.append(lifts) }
        return overlays
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var mapID = ""
        var frameSelection = 0
        var selected: [Double]?
        var partial: [TrackLine] = []
        var trackStart: Date?
        var trackCount = 0
        var recenter = 0
        var focused = false
        var style = ""
        var tilted: Bool?
        var runs: [Piste] = []
        var lifts: [Piste] = []
        var onTap: ((CLLocationCoordinate2D, Double) -> Void)?

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: view)
            // Le nom peut dépasser largement le tracé. Toute son étiquette est tactile.
            if let label = view.annotations.compactMap({ $0 as? NameLabel }).first(where: {
                guard let marker = view.view(for: $0), !marker.isHidden, marker.alpha > 0.1 else { return false }
                return marker.bounds.contains(marker.convert(point, from: view))
            }) {
                onTap?(label.coordinate, 12)
                return
            }
            let center = view.convert(point, toCoordinateFrom: view)
            let edge = view.convert(CGPoint(x: point.x + 18, y: point.y), toCoordinateFrom: view)
            let radius = Geo.distance(center.latitude, center.longitude, edge.latitude, edge.longitude)
            onTap?(center, min(160, max(8, radius)))
        }

        /// Une fois zoomé, affiche le nom des pistes visibles.
        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            var wanted: [String: NameLabel] = [:]
            var occupied: [CGRect] = []
            let span = mapView.region.span.latitudeDelta
            if mapView.region.span.latitudeDelta < 0.035 {
                let visible = mapView.visibleMapRect
                for (isLift, lines) in [(true, lifts), (false, runs)] {
                    for run in lines where !run.n.isEmpty {
                        let title = isLift ? "↑ " + run.n : run.n
                        guard wanted[title] == nil else { continue }
                        let coordinates = run.coordinates
                        guard !coordinates.isEmpty else { continue }
                        let middle = coordinates[coordinates.count / 2]
                        if visible.contains(MKMapPoint(middle)) {
                            let point = mapView.convert(middle, toPointTo: mapView)
                            let width = min(200, 22 + CGFloat(run.n.count) * 7)
                            let height: CGFloat = span > 0.016 ? 54 : 31
                            let rect = CGRect(x: point.x - width/2, y: point.y - height/2, width: width, height: height)
                            guard mapView.bounds.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) else { continue }
                            occupied.append(rect)
                            wanted[title] = NameLabel(title, color: isLift ? .darkGray : Difficulty(run.d).color, at: middle)
                        }
                    }
                }
            }
            let shown = mapView.annotations.compactMap { $0 as? NameLabel }
            mapView.removeAnnotations(shown.filter { wanted[$0.name] == nil })
            let existing = Set(shown.map(\.name))
            mapView.addAnnotations(wanted.values.filter { !existing.contains($0.name) })
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let name = annotation as? NameLabel else { return nil }
            let view = MKAnnotationView(annotation: name, reuseIdentifier: nil)
            let label = UILabel()
            label.text = "  \(name.name)  "
            label.font = .systemFont(ofSize: 12, weight: .bold)
            label.textColor = name.color == .systemGreen ? .black : .white
            label.backgroundColor = name.color == .label ? .black : name.color
            label.layer.cornerRadius = 5
            label.clipsToBounds = true
            label.sizeToFit()
            view.addSubview(label)
            view.frame = label.bounds
            view.collisionMode = .rectangle
            view.displayPriority = .defaultHigh
            // Le point bleu du skieur reste au-dessus des noms.
            view.zPriority = .min
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let snow = overlay as? SnowLayer { return snow.renderer }
            if let overlay = overlay as? Overlay {
                let renderer = MKMultiPolylineRenderer(multiPolyline: overlay)
                renderer.strokeColor = overlay.color
                renderer.lineWidth = overlay.width
                if overlay.dashed { renderer.lineDashPattern = [4, 4] }
                return renderer
            }
            if let selected = overlay as? SelectedLine {
                let renderer = MKPolylineRenderer(polyline: selected)
                renderer.strokeColor = UIColor(Alpine.pine)
                renderer.lineWidth = 8
                renderer.lineCap = .round
                return renderer
            }
            if let line = overlay as? TrackLine {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = .skiTrace
                renderer.lineWidth = 4
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
