import MapKit
import SwiftUI

/// Revivre sa journée : les descentes au ralenti avec la vitesse du moment,
/// les remontées et les pauses en accéléré.
struct ReplayView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PisteStore.self) private var pistes
    let track: DayTrack
    let resort: Resort?
    let photos: [DayPhoto]

    @State private var time = Date.distantPast
    @State private var playing = false
    /// Accélération pendant les descentes.
    @State private var factor = 4.0
    @State private var follow = true
    @State private var piste: String?
    @State private var opened: DayPhoto?
    @AppStorage("replaySkipPauses") private var skipPauses = true
    @AppStorage("replay3D") private var threeD = true
    @AppStorage("mapSnow") private var snow = true
    /// La dernière pause sautée, et quand : ses photos restent montrées un instant.
    @State private var jumped: (pause: ClosedRange<Date>, at: Date)?

    private var start: Date { track.points.first?.time ?? .now }
    private var end: Date { track.points.last?.time ?? .now }
    private var index: Int { track.index(at: time) }
    private var runs: [Segment] { track.segments.filter { $0.kind == .run } }
    private var segment: Segment? { track.segments.first { index >= $0.start && index <= $0.end } }

    private var isRun: Bool { segment?.kind == .run }
    private var rate: Double { isRun ? factor : max(120, factor * 15) }

    /// Position, vitesse et altitude à l'instant exact, entre deux relevés.
    private var now: TrackPoint {
        var point = track.points[index]
        guard index + 1 < track.points.count else { return point }
        let next = track.points[index + 1]
        let gap = next.time.timeIntervalSince(point.time)
        guard gap > 0, gap <= 30 else { return point }
        let share = min(1, max(0, time.timeIntervalSince(point.time) / gap))
        point.lat += (next.lat - point.lat) * share
        point.lon += (next.lon - point.lon) * share
        point.alt += (next.alt - point.alt) * share
        point.speed += (next.speed - point.speed) * share
        return point
    }

    /// Pointe atteinte depuis le début de la descente en cours.
    private var runMax: Double {
        guard let segment, segment.kind == .run else { return 0 }
        return track.points[segment.start...index].map(\.speed).max() ?? 0
    }

    /// La dernière photo prise dans les minutes précédentes.
    private var recentPhoto: DayPhoto? {
        if let jumped, Date().timeIntervalSince(jumped.at) < 3,
           let photo = photos.last(where: { jumped.pause.contains($0.date) }) { return photo }
        return photos.last { $0.date <= time && time.timeIntervalSince($0.date) < max(30, rate * 4) }
    }

    private var status: String {
        guard let segment else { return String(localized: "Pause") }
        if segment.kind == .lift { return String(localized: "Remontée") }
        let number = (runs.firstIndex { $0.start == segment.start } ?? 0) + 1
        return String(localized: "Descente \(number)/\(runs.count)") + (piste.map { " · \($0)" } ?? "")
    }

    var body: some View {
        NavigationStack {
            ReplayMapView(track: track, map: resort.map { pistes.map(for: $0) }, index: index,
                          position: CLLocationCoordinate2D(latitude: now.lat, longitude: now.lon),
                          photos: photos, follow: follow, threeD: threeD, snow: snow) { opened = $0 }
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .leading) { MapStyleButtons(threeD: $threeD, snow: $snow) }
                .overlay(alignment: .topLeading) {
                    if let photo = recentPhoto {
                        Button { opened = photo } label: { PhotoThumbnail(photo: photo, side: 120) }
                            .shadow(radius: 6)
                            .padding()
                    }
                }
                .overlay(alignment: .topTrailing) { if isRun { speedometer } }
                .safeAreaInset(edge: .bottom) { controls }
                .navigationTitle(start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Fermer") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Suivre le skieur", systemImage: follow ? "location.fill" : "location") { follow.toggle() }
                    }
                }
                .sheet(item: $opened) { PhotoViewer(photos: photos, current: $0.id) }
                .onAppear { time = start }
                .task(id: playing) {
                    var last = Date()
                    while playing, !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(50))
                        let tick = Date()
                        advance(by: tick.timeIntervalSince(last))
                        last = tick
                    }
                }
                .onChange(of: index) { updatePiste() }
        }
    }

    private func advance(by elapsed: TimeInterval) {
        var next = time.addingTimeInterval(elapsed * rate)
        // L'accéléré ne doit pas avaler le début de la descente suivante.
        if !isRun, let run = runs.first(where: { track.points[$0.start].time > time }) {
            next = min(next, track.points[run.start].time)
        }
        if skipPauses, let pause = track.pauses.first(where: { $0.upperBound > time && $0.lowerBound <= next }) {
            next = pause.upperBound.addingTimeInterval(1)
            jumped = (pause, Date())
        }
        time = min(next, end)
        if time >= end { playing = false }
    }

    private var speedometer: some View {
        VStack(spacing: 0) {
            Text(Format.speed(now.speed))
                .font(.system(size: 56, weight: .black)).italic().foregroundStyle(Alpine.lime)
                .contentTransition(.numericText())
            Text("km/h").font(.subheadline.bold())
            Text("max \(Format.speed(runMax))").font(.caption).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(minWidth: 112)
        .padding(10)
        .foregroundStyle(Alpine.ivory).background(Alpine.ink, in: .rect(cornerRadius: 18))
        .padding()
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        let point = now
        return VStack(spacing: 8) {
            HStack {
                Text(point.time, format: .dateTime.hour().minute()).font(.headline)
                Spacer()
                if !isRun {
                    Label("×\(Int(rate))", systemImage: "forward.fill").foregroundStyle(.secondary)
                    Spacer()
                }
                Text("\(Format.meters(point.alt)) m").font(.headline)
            }
            .monospacedDigit()
            Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Toggle("Sauter les pauses", isOn: $skipPauses)
                .font(.subheadline)
            Slider(value: Binding(get: { time.timeIntervalSince(start) },
                                  set: { time = start.addingTimeInterval($0) }),
                   in: 0...max(1, end.timeIntervalSince(start)))
            HStack(spacing: 28) {
                Button("Descente précédente", systemImage: "backward.end.fill") {
                    let earlier = runs.last { track.points[$0.start].time < time.addingTimeInterval(-3) }
                    time = earlier.map { track.points[$0.start].time } ?? start
                }
                Button(playing ? String(localized: "Pause") : String(localized: "Lecture"), systemImage: playing ? "pause.fill" : "play.fill") {
                    if time >= end { time = start }
                    playing.toggle()
                }
                .font(.title)
                Button("Descente suivante", systemImage: "forward.end.fill") {
                    if let next = runs.first(where: { track.points[$0.start].time > time }) {
                        time = track.points[next.start].time
                    }
                }
                Picker("Rythme des descentes", selection: $factor) {
                    ForEach([1.0, 2, 4, 8, 15, 30, 60], id: \.self) { Text("×\(Int($0))").tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            .labelStyle(.iconOnly)
        }
        .padding()
        .foregroundStyle(Alpine.ivory).background(Alpine.ink, in: .rect(cornerRadius: 18))
        .padding(.horizontal)
    }

    private func updatePiste() {
        guard let resort, segment?.kind == .run else { piste = nil; return }
        let point = track.points[index]
        let found = pistes.map(for: resort).nearestRun(lat: point.lat, lon: point.lon, within: 35)
        if let name = found?.n, !name.isEmpty { piste = name }
    }
}

struct ReplayMapView: UIViewRepresentable {
    let track: DayTrack
    let map: ResortMap?
    let index: Int
    let position: CLLocationCoordinate2D
    let photos: [DayPhoto]
    let follow: Bool
    let threeD: Bool
    let snow: Bool
    let open: (DayPhoto) -> Void

    fileprivate final class Trace: MKPolyline {
        var color: UIColor = .skiTrace
        var width: CGFloat = 5
    }
    fileprivate final class Skier: MKPointAnnotation {}
    fileprivate final class Shot: MKPointAnnotation { var photo: DayPhoto? }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView()
        view.delegate = context.coordinator
        if let map {
            view.addOverlays(PisteMapView.makeOverlays(map), level: .aboveRoads)
        }
        let coordinates = track.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let whole = trace(coordinates[...], color: .systemGray, width: 3)
        view.addOverlay(whole, level: .aboveLabels)
        view.setVisibleMapRect(whole.boundingMapRect, edgePadding: .init(top: 60, left: 40, bottom: 220, right: 40), animated: false)
        if let first = coordinates.first {
            context.coordinator.skier.coordinate = first
            view.addAnnotation(context.coordinator.skier)
        }
        view.addAnnotations(photos.map { photo in
            let shot = Shot()
            shot.coordinate = photo.coordinate
            shot.photo = photo
            return shot
        })
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.open = open
        guard track.points.indices.contains(index) else { return }
        let moved = position.latitude != coordinator.skier.coordinate.latitude
            || position.longitude != coordinator.skier.coordinate.longitude
        if coordinator.snow != snow {
            coordinator.snow = snow
            view.applyStyle(snow: snow, around: position)
        }
        let tiltChanged = coordinator.threeD != threeD
        coordinator.threeD = threeD
        if tiltChanged, !follow, let camera = view.camera.copy() as? MKMapCamera {
            camera.pitch = threeD ? 65 : 0
            view.setCamera(camera, animated: true)
        }
        guard moved || tiltChanged || index != coordinator.index || follow != coordinator.follow else { return }
        coordinator.skier.coordinate = position

        if index != coordinator.index {
            // Retour en arrière : on efface et on redessine.
            if index < coordinator.index {
                view.removeOverlays(coordinator.finished + [coordinator.current].compactMap { $0 })
                coordinator.finished = []
                coordinator.current = nil
            }
            coordinator.index = index
            // Les segments terminés sont tracés une fois ; seul celui en cours est refait.
            for segment in track.segments.dropFirst(coordinator.finished.count) where segment.end < index {
                let line = line(for: segment, upTo: segment.end)
                coordinator.finished.append(line)
                view.addOverlay(line, level: .aboveLabels)
            }
            if let current = coordinator.current { view.removeOverlay(current) }
            coordinator.current = track.segments.first { $0.start < index && index <= $0.end }
                .map { line(for: $0, upTo: index) }
            if let current = coordinator.current { view.addOverlay(current, level: .aboveLabels) }
        }

        if follow {
            // De près dans les descentes, de plus haut sinon, avec un zoom progressif.
            let inRun = track.segments.contains { $0.kind == .run && index >= $0.start && index <= $0.end }
            let target: CLLocationDistance = inRun ? 1800 : 5000
            coordinator.distance = coordinator.follow ? coordinator.distance + (target - coordinator.distance) * 0.12 : target
            // En 3D, la caméra se tourne doucement vers là où va le skieur.
            var heading = 0.0
            if threeD {
                let ahead = track.points[min(index + 30, track.points.count - 1)]
                if Geo.distance(position.latitude, position.longitude, ahead.lat, ahead.lon) > 40 {
                    let east = (ahead.lon - position.longitude) * cos(position.latitude * .pi / 180)
                    let bearing = atan2(east, ahead.lat - position.latitude) * 180 / .pi
                    let turn = (bearing - coordinator.heading + 540).truncatingRemainder(dividingBy: 360) - 180
                    coordinator.heading = (coordinator.heading + turn * 0.05 + 360).truncatingRemainder(dividingBy: 360)
                }
                heading = coordinator.heading
            }
            view.camera = MKMapCamera(lookingAtCenter: position, fromDistance: coordinator.distance,
                                      pitch: threeD ? 65 : 0, heading: heading)
        }
        coordinator.follow = follow
    }

    /// Descentes en violet épais, remontées en jaune fin.
    private func line(for segment: Segment, upTo index: Int) -> Trace {
        let coordinates = track.points[segment.start...index]
            .map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        return segment.kind == .run
            ? trace(coordinates[...], color: .skiTrace, width: 7)
            : trace(coordinates[...], color: .systemYellow, width: 3)
    }

    private func trace(_ coordinates: ArraySlice<CLLocationCoordinate2D>, color: UIColor, width: CGFloat) -> Trace {
        let list = Array(coordinates)
        let line = Trace(coordinates: list, count: list.count)
        (line.color, line.width) = (color, width)
        return line
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        fileprivate let skier = Skier()
        fileprivate var finished: [Trace] = []
        fileprivate var current: Trace?
        var index = -1
        var follow = false
        var snow: Bool?
        var threeD: Bool?
        var distance: CLLocationDistance = 1800
        var heading = 0.0
        var open: ((DayPhoto) -> Void)?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let snow = overlay as? SnowLayer { return snow.renderer }
            if let line = overlay as? Trace {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = line.color
                renderer.lineWidth = line.width
                return renderer
            }
            if let pistes = overlay as? PisteMapView.Overlay {
                let renderer = MKMultiPolylineRenderer(multiPolyline: pistes)
                renderer.strokeColor = pistes.color.withAlphaComponent(0.45)
                renderer.lineWidth = pistes.width
                if pistes.dashed { renderer.lineDashPattern = [4, 4] }
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
            view.displayPriority = .required
            if annotation is Skier {
                view.glyphImage = UIImage(systemName: "figure.skiing.downhill")
                view.markerTintColor = .skiTrace
                view.zPriority = .max
            } else {
                view.glyphImage = UIImage(systemName: "camera.fill")
                view.markerTintColor = .systemTeal
            }
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let photo = (view.annotation as? Shot)?.photo else { return }
            mapView.deselectAnnotation(view.annotation, animated: false)
            open?(photo)
        }
    }
}
