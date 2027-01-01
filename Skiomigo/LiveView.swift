import SwiftUI

struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: .rect(cornerRadius: 16))
        .shadow(color: Theme.night.opacity(0.08), radius: 6, y: 3)
    }
}

struct StatsGrid: View {
    let stats: SessionStats

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            StatTile(title: "Dénivelé skié", value: Format.meters(stats.verticalDrop), unit: "m")
            StatTile(title: "Distance à ski", value: Format.kilometers(stats.skiDistance), unit: "km")
            StatTile(title: "Vitesse max", value: Format.speed(stats.maxSpeed), unit: "km/h")
            StatTile(title: "Vitesse moyenne", value: Format.speed(stats.averageSpeed), unit: "km/h")
            StatTile(title: "Descentes", value: "\(stats.runCount)")
            StatTile(title: "Calories", value: Format.meters(stats.calories), unit: "kcal")
            StatTile(title: "Altitude max", value: Format.meters(max(0, stats.maxAltitude)), unit: "m")
            StatTile(title: "Durée", value: Format.duration(stats.duration))
            StatTile(title: "Distance totale", value: Format.kilometers(stats.totalDistance), unit: "km")
            StatTile(title: "Temps de glisse", value: Format.duration(stats.movingTime))
        }
    }
}

struct LiveView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(SessionStore.self) private var store
    @Environment(LiveLink.self) private var link
    @Environment(PisteStore.self) private var pistes
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var game: SkiGameDay?
    @State private var confirmingStop = false
    @State private var starting = false
    @AppStorage("weatherOptIn") private var weatherEnabled = false
    @State private var weather: Weather?
    @State private var showWeather = false
    @State private var expanded = false

    private var watch: LiveState? { link.mirrored }
    private var active: Bool { recorder.isRecording || watch != nil }
    private var stats: SessionStats { watch?.stats ?? recorder.stats }
    private var paused: Bool { watch?.isPaused ?? recorder.isPaused }
    private var phase: Segment.Kind? { watch.map(\.phase) ?? recorder.phase }
    private var altitude: Double? { watch.map(\.altitude) ?? recorder.altitude }
    private var profile: [Double] {
        if let watch { return watch.profile ?? [] }
        let points = recorder.points.suffix(600)
        return stride(from: points.startIndex, to: points.endIndex, by: max(1, points.count / 120)).map { points[$0].alt }
    }
    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        TimelineView(.periodic(from: .now, by: active ? 1 : 5)) { tick in
            GeometryReader { geo in
                let split = (geo.size.width + geo.safeAreaInsets.trailing - geo.safeAreaInsets.leading) / 2
                HStack(spacing: 0) {
                Group {
                    if active { live(tick.date) } else { welcome(tick.date) }
                }.animation(reduce ? nil : .easeOut(duration: 0.3), value: active)
                .frame(width: wide ? split : geo.size.width, height: geo.size.height)
                if wide {
                    if active {
                        ScrollView {
                            VStack(spacing: 18) {
                                StatsGrid(stats: stats)
                                conditions
                            }.padding()
                        }.frame(maxWidth: .infinity).background(Theme.snow)
                    } else {
                        PistesView().environment(\.horizontalSizeClass, .compact).frame(maxWidth: .infinity)
                    }
                }
            }
            }
        }
        .onAppear { recorder.startLocating() }
        .onDisappear { recorder.stopLocating() }
        .task(id: "\(recorder.location != nil) \(weatherEnabled)") {
            weather = nil
            while !Task.isCancelled, weatherEnabled, let here = recorder.location {
                let fresh = await WeatherService.current(at: here)
                guard !Task.isCancelled else { return }
                weather = fresh
                try? await Task.sleep(for: .seconds(900))
            }
        }
        .fullScreenCover(item: $game) { SkiGameView(day: $0) }
        .sheet(isPresented: $showWeather) {
            conditions.padding().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .confirmationDialog("Terminer la sortie ?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Terminer et enregistrer", role: .destructive) {
                if watch != nil { link.stopRemote() } else { PhoneRecording.stop(recorder, store); link.publish() }
            }
        }
    }

    private func welcome(_ date: Date) -> some View {
        let fix = recorder.hasFix(at: date)
        let resort = fix ? recorder.location.flatMap { pistes.resort(at: $0.coordinate) } : nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Wordmark().font(.title2).foregroundStyle(Alpine.lime)
                Spacer()
                if link.isReachable { Image(systemName: "applewatch.radiowaves.left.and.right").accessibilityLabel("Apple Watch") }
            }
            Spacer(minLength: 12)
            VStack(alignment: .leading, spacing: 12) {
                Label("Suivi GPS", systemImage: "figure.skiing.downhill")
                    .font(.subheadline.bold()).foregroundStyle(Alpine.lime)
                Text(resort?.name ?? String(localized: "Prêt à skier ?"))
                    .font(.system(size: 42, weight: .black)).italic().tracking(-1.3)
                    .minimumScaleFactor(0.65).lineLimit(2)
                HStack(spacing: 12) {
                    if weatherEnabled, let weather {
                        Button { showWeather = true } label: {
                            HStack(spacing: 7) {
                                Text("\(Int(weather.temperature.rounded()))°C")
                                Image(systemName: weather.summary.symbol)
                                if weather.freshSnow > 0 { Text("+\(Int(weather.freshSnow)) cm") }
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                        }
                    }
                    Label(recorder.authorizationDenied ? String(localized: "GPS refusé") : recorder.approximate ? String(localized: "Position approximative") : fix ? String(localized: "GPS prêt") : String(localized: "Recherche GPS…"),
                          systemImage: fix ? "location.fill" : "location.slash")
                    if fix, let altitude {
                        Label(Format.meters(altitude) + " m", systemImage: "mountain.2.fill")
                    }
                }.font(.subheadline.bold()).minimumScaleFactor(0.7).buttonStyle(.plain)
                    .foregroundStyle(fix ? Alpine.ivory : .orange).lineLimit(1)
                if recorder.approximate {
                    Text("Activez « Position exacte » dans Réglages pour enregistrer vos descentes.")
                        .font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                }
                action.padding(.top, 6)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(Alpine.ink.opacity(0.91), in: .rect(cornerRadius: 28))
                .overlay { RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.18)) }
        }
        .foregroundStyle(Alpine.ivory).padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 20)
        .background {
            GeometryReader { geo in
                Image("AlpinePoster").resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                    .overlay(LinearGradient(colors: [Alpine.ink.opacity(0.76), .clear, Alpine.ink.opacity(0.65)],
                                            startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }.ignoresSafeArea()
        }
    }

    private func live(_ date: Date) -> some View {
        let stale = watch.map { date.timeIntervalSince($0.date) > 10 } ?? false
        let valid = !stale && (watch.map { $0.validGPS != false } ?? recorder.hasFix(at: date))
        let status: LocalizedStringKey = stale ? "Connexion perdue" : paused ? "En pause" : !valid ? "Recherche GPS…" : phase == .lift ? "Remontée" : phase == .run ? "Descente" : "Enregistrement"
        let lift = phase == .lift && !paused
        return ScrollView {
            VStack(spacing: 14) {
                HStack {
                    Circle().fill(valid && !paused ? Alpine.lime : .orange).frame(width: 13, height: 13)
                    Text(status).bold()
                    Spacer()
                    Text(Alpine.clock(stats.duration)).monospacedDigit()
                }.font(.title3).minimumScaleFactor(0.7)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(!valid ? "–" : lift ? Format.meters(altitude ?? 0) : Format.speed(paused ? 0 : watch?.speed ?? recorder.speed))
                        .font(.system(size: 144, weight: .black)).fontWidth(.condensed).monospacedDigit()
                    Text(lift ? "m" : "km/h").font(.title.bold())
                }.italic().lineLimit(1).minimumScaleFactor(0.4).accessibilityElement(children: .combine)
                HStack {
                    if let watch {
                        Label(stale ? Format.duration(date.timeIntervalSince(watch.date)) : "Apple Watch", systemImage: stale ? "applewatch.slash" : "applewatch")
                        if watch.heartRate > 0 && !stale { Label("\(Int(watch.heartRate)) bpm", systemImage: "heart.fill") }
                    }
                    Spacer()
                    if let altitude, valid, !lift { Text("Altitude \(Format.meters(altitude)) m") }
                }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                let values = profile
                if let high = values.max(), let low = values.min(), values.count > 1 {
                    HStack {
                        VStack(alignment: .trailing) {
                            Text("\(Format.meters(high)) m")
                            Spacer()
                            Text("\(Format.meters(low)) m")
                        }.font(.caption2.monospacedDigit()).frame(height: 82)
                    ElevationLine(values: values).frame(height: 82).background {
                        VStack { Divider(); Spacer(); Divider(); Spacer(); Divider() }
                    }
                    }
                }
                HStack(alignment: .top, spacing: 8) {
                    metric("Dénivelé skié", Format.meters(stats.verticalDrop) + " m", "arrow.down.right")
                    metric("Distance à ski", Format.kilometers(stats.skiDistance) + " km", "point.topleft.down.to.point.bottomright.curvepath")
                    metric("Descentes", String(stats.runCount), "flag.checkered")
                }
                if lift, valid, watch == nil, recorder.segments.contains(where: { $0.kind == .run }) {
                    Button {
                        game = SkiGameDay(points: recorder.points, segments: recorder.segments, latest: true)
                    } label: {
                        Label("Rejouer mes pistes", systemImage: "gamecontroller.fill")
                    }.buttonStyle(.bordered).tint(Alpine.lime)
                }
                if !wide {
                    DisclosureGroup("Statistiques", isExpanded: $expanded) {
                        StatsGrid(stats: stats).padding(.vertical)
                    }.tint(Alpine.lime)
                    conditions
                }
            }.padding(.horizontal, 24).padding(.top, 18)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if link.isLost(at: date) {
                    Button {
                        link.forgetRemote()
                        start()
                    } label: {
                        Label("Démarrer sur l'iPhone", systemImage: "play.fill")
                            .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 60)
                            .foregroundStyle(Alpine.ink).background(Alpine.lime, in: .rect(cornerRadius: 19))
                    }.buttonStyle(.plain).disabled(starting || link.stopping)
                }
                action
            }.padding(.horizontal, 24).padding(.vertical, 10).background(Alpine.ink)
        }
        .foregroundStyle(Alpine.ivory)
        .background { Alpine.ink.overlay { Relief() }.ignoresSafeArea() }
        .environment(\.colorScheme, .dark)
    }

    private func metric(_ key: LocalizedStringKey, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.headline).foregroundStyle(Alpine.lime)
            Text(value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(key).font(.caption).lineLimit(2).foregroundStyle(Alpine.ivory.opacity(0.8))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(.white.opacity(0.09), in: .rect(cornerRadius: 16))
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var conditions: some View {
        if weatherEnabled, let weather { WeatherCard(title: "Météo ici", weather: weather) }
    }

    private func start() {
        starting = true
        Task {
            defer { starting = false }
            await HealthSync.requestAuthorization()
            await RecordingNotifier.requestAuthorization()
            guard !active else { return }
            recorder.start()
            if recorder.isRecording { link.publish(); await HealthSync.openWatchApp() }
        }
    }

    private var action: some View {
        Button {
            if active { confirmingStop = true }
            else if let pending = store.pending {
                if store.finish(pending), HealthSync.isEnabled { PhoneRecording.sync(pending, store) }
            } else if recorder.authorizationDenied || recorder.approximate {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } else { start() }
        } label: {
            Group {
                if starting || link.stopping { ProgressView().tint(.white) }
                else if active { Label(watch == nil ? String(localized: "Terminer") : String(localized: "Terminer sur la montre"), systemImage: "stop.fill") }
                else if store.pending != nil { Label("Réessayer", systemImage: "arrow.clockwise") }
                else if recorder.authorizationDenied || recorder.approximate { Label("Réglages", systemImage: "gearshape") }
                else { Label("Démarrer", systemImage: "play.fill") }
            }.font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 60)
                .foregroundStyle(active ? Alpine.ivory : Alpine.ink).background(active ? Alpine.ink : Alpine.lime, in: .rect(cornerRadius: 19))
                .overlay { if active { RoundedRectangle(cornerRadius: 19).stroke(Alpine.ivory, lineWidth: 2) } }
        }.buttonStyle(.plain).disabled(starting || link.stopping)
    }
}
