import Charts
import CoreLocation
import SwiftUI

struct HistoryView: View {
    @Environment(SessionStore.self) private var store
    @AppStorage("weight") private var weight = 75.0
    @AppStorage("weatherOptIn") private var weatherEnabled = false
    @AppStorage("health") private var healthEnabled = true
    @State private var toDelete: SessionSummary?
    @State private var selection: UUID?
    @Environment(LiveLink.self) private var link
    @State private var idle = IdleSettings.current
    @Environment(\.horizontalSizeClass) private var sizeClass

    @Environment(PisteStore.self) private var pistes
    #if DEBUG
    @State private var settings = UserDefaults.standard.bool(forKey: "previewSettings")
    #else
    @State private var settings = false
    #endif
    @AppStorage("showDayPhoto") private var showDayPhoto = false
    @State private var season: Int?
    @State private var summaries: [UUID: SkiDaySummary] = [:]
    @State private var summaryRevision = -1

    private func refreshDays() async {
        let revision = store.revision
        let groups = Dictionary(grouping: store.sessions) { Calendar.current.startOfDay(for: $0.startDate) }
        var result: [UUID: SkiDaySummary] = [:]
        for (day, items) in groups {
            guard let first = items.first else { continue }
            if items.count == 1 {
                result[first.id] = SkiDaySummary(first)
                continue
            }
            let files = items.map { ($0.id, store.url($0.id)) }
            let summary = await Task.detached(priority: .userInitiated) { () -> SkiDaySummary? in
                var sessions: [SkiSession] = []
                for (id, file) in files {
                    guard let session = SessionStore.read(file), session.id == id else { return nil }
                    sessions.append(session.forJournal())
                }
                return SkiDaySummary(day: day, sessions: sessions)
            }.value
            guard !Task.isCancelled, store.revision == revision else { return }
            result[first.id] = summary
        }
        summaries = result
        summaryRevision = revision
    }
    @State private var replay: DayTrack?
    @State private var reliving: DayTrack?
    private let export = VideoExport.shared
    @State private var lastVideo = false
    @State private var sharing: DayTrack?
    @State private var opened: SkiSession?
    @State private var targetResort: Resort?
    private func winter(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return (c.year ?? 0) - ((c.month ?? 1) < 7 ? 1 : 0)
    }
    private var seasons: [Int] { Set(store.sessions.map { winter($0.startDate) } + [winter(.now)]).sorted(by: >) }
    private var selectedYear: Int { season ?? winter(.now) }
    private var filtered: [SessionSummary] {
        store.sessions.filter { selectedYear == 0 || winter($0.startDate) == selectedYear }
    }
    private var days: [[SessionSummary]] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.startDate) }
            .sorted { $0.key > $1.key }.map { $0.value }
    }
    private func resort(_ item: SessionSummary) -> Resort? {
        item.first.flatMap { pistes.resort(at: .init(latitude: $0.lat, longitude: $0.lon)) }
    }

    private func duration(_ title: LocalizedStringKey, _ value: Binding<Int>, _ choices: [Int]) -> some View {
        Picker(title, selection: value) {
            Text("Jamais").tag(0)
            ForEach(choices, id: \.self) { minutes in
                Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).tag(minutes)
            }
        }
    }

    private var lateTime: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: idle.lateTime / 60, minute: idle.lateTime % 60, second: 0, of: .now) ?? .now },
                set: { date in
                    let time = Calendar.current.dateComponents([.hour, .minute], from: date)
                    idle.lateTime = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                })
    }

    private var preferences: some View {
        NavigationStack {
            Form {
                SupportSection()
                Section {
                    duration("Pause automatique", $idle.pauseAfter, [1, 2, 3, 5, 10, 15])
                    duration("Arrêt après un long arrêt", $idle.maxIdle, [30, 60, 90, 120, 180])
                    duration("Arrêt en fin de journée", $idle.lateIdle, [5, 10, 15, 30, 60])
                    if idle.lateIdle > 0 {
                        DatePicker("Fin de journée à partir de", selection: lateTime, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Arrêts")
                } footer: {
                    Text("Temps sans bouger avant que l'enregistrement se mette en pause ou se termine. Aussi appliqué à la montre.")
                }
                .onChange(of: idle) {
                    idle.save()
                    link.sendSettings()
                }
                Section {
                    Toggle("Photo de couverture", isOn: $showDayPhoto)
                    Toggle("Météo", isOn: $weatherEnabled)
                } footer: {
                    Text("Si activée, la météo envoie les dates, la position et l’altitude arrondies à Open-Meteo. Ses journaux peuvent garder l’adresse IP et les coordonnées pendant 90 jours.")
                }
                Section {
                    Toggle("Apple Santé", isOn: $healthEnabled)
                        .onChange(of: healthEnabled) { Task { await HealthSync.requestAuthorization() } }
                } footer: {
                    Text("Enregistre les sorties de l'iPhone comme entraînements et lit votre poids.")
                }
                Section {
                    Stepper("Poids : \(Int(weight)) kg", value: $weight, in: 25...180)
                } footer: {
                    Text("Sert à estimer les calories sur iPhone. La montre utilise ses propres mesures.")
                }
            }
            .navigationTitle("Réglages")
            .toolbar { Button("Fermer") { settings = false } }
        }
    }

    private func card(_ item: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.startDate, format: .dateTime.weekday(.wide).day().month(.wide).year()).font(.subheadline)
            HStack {
                Text(resort(item)?.name ?? String(localized: "Sorties")).font(.title.weight(.black)).italic()
                if showDayPhoto && PhotoLibrary.isAllowed {
                    Spacer()
                    DayCover(date: item.startDate)
                }
            }
            if summaryRevision != store.revision {
                ProgressView()
            } else if let summary = summaries[item.id] {
                ElevationLine(values: summary.profile).frame(height: 52)
                HStack {
                    Text("\(summary.runCount) descentes")
                    Spacer()
                    Text("↓ \(Format.meters(summary.verticalDrop)) m")
                        .accessibilityLabel("Dénivelé skié").accessibilityValue("\(Format.meters(summary.verticalDrop)) m")
                    if let w = item.weather { Label("\(Int(w.temperature))°", systemImage: w.summary.symbol) }
                }.font(.subheadline.bold()).monospacedDigit()
            } else { Text("Lecture impossible") }
            HStack {
                Button {
                    targetResort = resort(item)
                    let track = DayTrack(day: item.startDate, sessions: store.day(item.startDate))
                    guard track.points.count > 1 else { store.issue = String(localized: "Lecture impossible"); return }
                    replay = track
                } label: {
                    Label("Revivre ma journée", systemImage: "play.fill").font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(Alpine.ink)
                        .background(Alpine.lime, in: .rect(cornerRadius: 13))
                }
                Button {
                    targetResort = resort(item)
                    let track = DayTrack(day: item.startDate, sessions: store.day(item.startDate))
                    guard track.points.count > 1 else { store.issue = String(localized: "Lecture impossible"); return }
                    sharing = track
                } label: {
                    Image(systemName: "video.fill").frame(width: 48, height: 44).background(.white.opacity(0.16), in: .rect(cornerRadius: 13))
                }.accessibilityLabel("Partager une vidéo")
                Button {
                    targetResort = resort(item)
                    let track = DayTrack(day: item.startDate, sessions: store.day(item.startDate))
                    guard track.points.count > 1 else { store.issue = String(localized: "Lecture impossible"); return }
                    reliving = track
                } label: {
                    Image(systemName: "figure.skiing.downhill").frame(width: 48, height: 44).background(.white.opacity(0.16), in: .rect(cornerRadius: 13))
                }.accessibilityLabel("Revivre une descente en 3D")
            }.buttonStyle(.plain)
        }
        .padding(18).foregroundStyle(Alpine.ivory)
        .background { Alpine.pine.overlay { Relief() } }
        .listRowInsets(EdgeInsets())
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if export.hasActivity {
                    Button { lastVideo = true } label: {
                        if let progress = export.progress {
                            ProgressView("Création de la vidéo…", value: progress)
                        } else {
                            Label("Dernière vidéo", systemImage: export.saved ? "checkmark.circle" : "film")
                        }
                    }
                }
                Section {
                    Picker("Saison", selection: Binding(get: { selectedYear }, set: { season = $0; selection = nil })) {
                        Text("Toutes les saisons").tag(0)
                        ForEach(seasons, id: \.self) { year in
                            Text(verbatim: "\(year) / \(year + 1)").tag(year)
                        }
                    }
                    if !filtered.isEmpty {
                        let totals = days.compactMap { $0.first.flatMap { summaries[$0.id] } }
                        if summaryRevision != store.revision {
                            ProgressView()
                        } else if totals.count == days.count {
                            HStack {
                                total("Sorties", String(totals.reduce(0) { $0 + $1.outings }))
                                total("Dénivelé skié", Format.meters(totals.reduce(0) { $0 + $1.verticalDrop }) + " m")
                                total("Distance à ski", Format.kilometers(totals.reduce(0) { $0 + $1.skiDistance }) + " km")
                            }
                            LabeledContent("Vitesse record", value: "\(Format.speed(totals.map(\.maxSpeed).max() ?? 0)) km/h")
                        } else { Text("Lecture impossible") }
                    } else { Text("Aucune sortie pour l'instant.").foregroundStyle(.secondary) }
                }
                ForEach(days, id: \.first?.id) { group in
                    if let first = group.first {
                        Section {
                            card(first)
                            ForEach(group) { item in
                                NavigationLink(value: item.id) {
                                    HStack {
                                        Image(systemName: item.source == "Apple Watch" ? "applewatch" : "iphone")
                                        Text(item.startDate, style: .time)
                                        Spacer()
                                        Text("\(Format.kilometers(item.stats.skiDistance)) km · \(Format.speed(item.stats.maxSpeed)) km/h")
                                    }.font(.subheadline.monospacedDigit())
                                }
                                .swipeActions { Button("Supprimer") { toDelete = item }.tint(.red) }
                            }
                        }
                    }
                }
            }
            .snowBackground()
            .task(id: store.revision) { await refreshDays() }
            .navigationTitle("Journal")
            .toolbar { Button("Réglages", systemImage: "gearshape") { settings = true } }
            .sheet(isPresented: $lastVideo) {
                NavigationStack {
                    ScrollView { ExportResult(export: export, inJournal: true).padding() }
                        .navigationTitle("Dernière vidéo")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("Fermer") { lastVideo = false } }
                        .onChange(of: export.hasActivity) { if !export.hasActivity { lastVideo = false } }
                }
            }
            .sheet(isPresented: $settings) { preferences }
            .fullScreenCover(isPresented: Binding(get: { replay != nil }, set: { if !$0 { replay = nil } })) {
                if let replay { ReplayView(track: replay, resort: targetResort, photos: PhotoLibrary.photos(during: replay)) }
            }
            .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
                if let sharing { ShareVideoView(track: sharing, resort: targetResort, photos: PhotoLibrary.photos(during: sharing)) }
            }
            .sheet(isPresented: Binding(get: { reliving != nil }, set: { if !$0 { reliving = nil } })) {
                if let reliving { RelivePicker(track: reliving, resort: targetResort) }
            }
            .alert("Supprimer cette sortie ?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { session in
                Button("Supprimer", role: .destructive) { store.delete(session) }
                Button("Annuler", role: .cancel) {}
            }
        } detail: {
            // La sélection est conservée quand on plie ou déplie l'appareil.
            if let session = opened, session.id == shownID {
                SessionView(session: session).id(session.id)
            } else {
                ContentUnavailableView("Aucune sortie", systemImage: "figure.skiing.downhill")
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: store.sessions.map(\.id)) {
            if let selection, !store.sessions.contains(where: { $0.id == selection }) { self.selection = nil }
            if selectedYear != 0 && !seasons.contains(selectedYear) { season = nil }
        }
        .task(id: "\(shownID?.uuidString ?? "")-\(store.revision)") {
            opened = shownID.flatMap { store.detail($0) }
        }
    }

    private var shownID: UUID? {
        selection ?? (sizeClass == .regular ? filtered.first?.id : nil)
    }

    private func total(_ key: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(key).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.weight(.black)).italic().lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DayCover: View {
    @Environment(SessionStore.self) private var store
    let date: Date
    @State private var photo: DayPhoto?
    var body: some View {
        Group {
            if let photo { PhotoThumbnail(photo: photo, side: 52) }
            else { Color.clear.frame(width: 1, height: 1) }
        }.task(id: date) {
            let day = DayTrack(day: date, sessions: store.day(date))
            photo = PhotoLibrary.photos(during: day).first { !$0.isVideo }
        }
    }
}

struct SessionView: View {
    @Environment(PisteStore.self) private var pistes
    @Environment(SessionStore.self) private var store
    @AppStorage("weatherOptIn") private var weatherEnabled = false
    @AppStorage("health") private var healthEnabled = true
    let session: SkiSession
    @State private var names: [Int: Piste] = [:]
    @State private var game: SkiGameDay?
    @State private var gpx: URL?
    @State private var photos: [DayPhoto] = []
    @State private var replay: DayTrack?
    @State private var reliving: DayTrack?
    @State private var sharing = false
    @AppStorage("defaultResort") private var defaultID = ""

    /// La station de la journée, d'après le début de la trace.
    private var resort: Resort? {
        guard let first = session.points.first else { return nil }
        let start = CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)
        let found = pistes.automatic(at: start, current: "", preferred: defaultID)
        return found?.contains(lat: first.lat, lon: first.lon) == true ? found : nil
    }

    private func loadPhotos() {
        let day = DayTrack(day: session.startDate, sessions: store.day(session.startDate))
        photos = PhotoLibrary.photos(during: day)
    }

    private var samples: [TrackPoint] {
        let step = max(1, session.points.count / 300)
        return stride(from: 0, to: session.points.count, by: step).map { session.points[$0] }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PisteMapView(track: session.points, showsUser: false)
                    .frame(height: 260)
                    .clipShape(.rect(cornerRadius: 14))
                Button {
                    replay = DayTrack(day: session.startDate, sessions: store.day(session.startDate))
                } label: {
                    Label("Revivre ma journée", systemImage: "play.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.points.count < 2)
                Button {
                    sharing = true
                } label: {
                    Label("Partager une vidéo", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)
                .disabled(session.points.count < 2)
                if !session.runs.isEmpty {
                    Button {
                        reliving = DayTrack(day: session.startDate, sessions: store.day(session.startDate))
                    } label: {
                        Label("Revivre une descente en 3D", systemImage: "figure.skiing.downhill")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }.buttonStyle(.bordered)
                    Button {
                        let day = DayTrack(day: session.startDate, sessions: store.day(session.startDate))
                        game = SkiGameDay(points: day.points, segments: day.segments)
                    } label: {
                        Label("Rejouer mes pistes", systemImage: "gamecontroller.fill")
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }.buttonStyle(.bordered)
                }
                Souvenir(session: session, station: resort?.name).id(session.id)
                DayPhotosSection(photos: photos, reload: loadPhotos)
                StatsGrid(stats: session.stats)
                if let weather = session.weather {
                    WeatherCard(title: "Météo de la sortie", weather: weather)
                } else if weatherEnabled {
                    Label("Météo indisponible pour l'instant (réseau requis).", systemImage: "cloud")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                if session.savedToHealth == true {
                    Label("Enregistrée dans Santé", systemImage: "heart.fill").font(.footnote).foregroundStyle(.secondary)
                } else if healthEnabled, session.source == "iPhone" {
                    Button("Ajouter à Santé", systemImage: "heart") {
                        PhoneRecording.sync(session, store, manual: true)
                    }
                    .buttonStyle(.bordered).disabled(store.syncing.contains(session.id))
                }

                Text("Altitude (m)").font(.headline)
                Chart(samples, id: \.time) {
                    LineMark(x: .value("Heure", $0.time), y: .value("Altitude", $0.alt))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)

                Text("Vitesse (km/h)").font(.headline)
                Chart(samples, id: \.time) {
                    LineMark(x: .value("Heure", $0.time), y: .value("Vitesse", $0.speed * 3.6))
                }
                .frame(height: 150)

                Text("Descentes").font(.headline)
                ForEach(Array(session.runs.enumerated()), id: \.element.id) { number, run in
                    HStack {
                        Circle()
                            .fill(names[run.id].map { Color(Difficulty($0.d).color) } ?? Color.gray.opacity(0.4))
                            .frame(width: 12, height: 12)
                        VStack(alignment: .leading) {
                            Text(names[run.id]?.n ?? String(localized: "Descente \(number + 1)"))
                            Text("\(Format.meters(run.vertical)) m · \(Format.kilometers(run.distance)) km · \(Format.duration(run.duration))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Format.speed(run.maxSpeed)) km/h").monospacedDigit()
                    }
                }
            }
            .padding()
        }
        .snowBackground()
        .navigationTitle(session.startDate.formatted(.dateTime.day().month(.wide).year()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("GPX", systemImage: "square.and.arrow.up") { gpx = GPX.write(store.original(session.id) ?? session) }
        }
        .fullScreenCover(item: $game) { SkiGameView(day: $0) }
        .sheet(isPresented: Binding(get: { gpx != nil }, set: { if !$0 { gpx = nil } })) {
            if let gpx { GPXSheet(file: gpx) }
        }
        .sheet(isPresented: Binding(get: { reliving != nil }, set: { if !$0 { reliving = nil } })) {
            if let reliving { RelivePicker(track: reliving, resort: resort) }
        }
        .sheet(isPresented: $sharing) {
            ShareVideoView(track: DayTrack(day: session.startDate, sessions: store.day(session.startDate)), resort: resort, photos: photos)
        }
        .fullScreenCover(isPresented: Binding(get: { replay != nil }, set: { if !$0 { replay = nil } })) {
            if let replay { ReplayView(track: replay, resort: resort, photos: photos) }
        }
        .task {
            loadPhotos()
            for run in session.runs where run.end < session.points.count {
                names[run.id] = pistes.piste(for: session.points[run.start...run.end])
                await Task.yield()
            }
            if weatherEnabled, session.weather == nil, let weather = await WeatherService.weather(for: session) {
                guard !Task.isCancelled, weatherEnabled else { return }
                store.update(session.id) { $0.weather = weather }
            }
        }
    }
}

struct GPXSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let view = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        view.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file) }
        return view
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum GPX {
    static func write(_ session: SkiSession) -> URL? {
        let formatter = ISO8601DateFormatter()
        let points = session.points.map {
            "<trkpt lat=\"\($0.lat)\" lon=\"\($0.lon)\"><ele>\($0.alt)</ele><time>\(formatter.string(from: $0.time))</time></trkpt>"
        }.joined(separator: "\n")
        let text = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Skiomigo" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>Ski</name><trkseg>
        \(points)
        </trkseg></trk></gpx>
        """
        let day = formatter.string(from: session.startDate).prefix(10)
        let url = URL.temporaryDirectory.appendingPathComponent("skiomigo-\(day)-\(session.id).gpx")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)) == nil ? nil : url
    }
}
