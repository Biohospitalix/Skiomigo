import CoreLocation
import SwiftUI

struct PistesView: View {
    @Environment(PisteStore.self) private var pistes
    @Environment(Recorder.self) private var recorder
    @AppStorage("resort") private var resortID = ""
    @AppStorage("defaultResort") private var defaultID = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var games = false
    @State private var exploration: Resort?
    @State private var liftSelection: LiftSelection?
    @State private var webcams: Resort?
    /// Colonne montrée sur écran étroit : la carte d'abord.
    @State private var column = NavigationSplitViewColumn.detail
    @State private var tapped: Piste?
    @State private var nearby: [Piste] = []
    @State private var hideRun = false
    /// Vrai quand on a choisi une station à la main : on ne suit plus la position.
    @State private var browsing = false
    @State private var recenter = 0
    @AppStorage("map3D") private var threeD = false
    @AppStorage("mapSnow") private var snow = true

    private var resort: Resort? { pistes.resorts.first { $0.id == resortID } }

    /// La position du skieur, si elle est dans la station affichée.
    private var here: CLLocationCoordinate2D? {
        guard let coordinate = recorder.location?.coordinate, let resort,
              resort.contains(lat: coordinate.latitude, lon: coordinate.longitude) else { return nil }
        return coordinate
    }

    private var currentPiste: Piste? {
        guard let here, let resort else { return nil }
        return pistes.map(for: resort).nearestRun(lat: here.latitude, lon: here.longitude, within: 40)
    }

    private func followPosition() {
        guard !browsing, let found = pistes.automatic(at: recorder.location?.coordinate,
                                                      current: resortID, preferred: defaultID),
              found.id != resortID else { return }
        resortID = found.id
        tapped = nil
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            ResortList(selected: resortID, favorite: $defaultID) { selected in
                resortID = selected.id
                tapped = nil
                browsing = true
                column = .detail
            }
        } detail: {
            ZStack(alignment: .bottom) {
                PisteMapView(map: resort.map { pistes.map(for: $0) }, mapID: resortID,
                             track: recorder.isRecording ? recorder.points : [],
                             focus: browsing ? nil : here, recenter: recenter,
                             threeD: threeD, snow: snow, highlight: hideRun ? nil : tapped ?? currentPiste) { coordinate in
                    guard let resort else { return }
                    let plan = pistes.map(for: resort)
                    let candidates = plan.runs.map { ($0, $0.distance(lat: coordinate.latitude, lon: coordinate.longitude)) }
                        .filter { $0.1 <= 60 }.sorted { $0.1 < $1.1 }
                    if let index = plan.closestLift(to: coordinate, closerThan: candidates.first?.1 ?? 60) {
                        liftSelection = LiftSelection(resort: resort, index: index)
                        return
                    }
                    var names = Set<String>()
                    nearby = candidates.map { $0.0 }.filter { !$0.n.isEmpty && names.insert($0.n).inserted }
                    tapped = nearby.first ?? candidates.first?.0
                    hideRun = false
                }
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .topLeading) {
                    if let resort {
                        HStack {
                            Button { exploration = resort } label: {
                                Label("Exploration", systemImage: "flag.checkered")
                            }
                            Button { games = true } label: {
                                Label("Jouer", systemImage: "gamecontroller.fill")
                            }
                        }.font(.subheadline.bold()).padding(12)
                            .background(.regularMaterial, in: .capsule).padding()
                    }
                }
                .overlay(alignment: .bottomLeading) { MapStyleButtons(threeD: $threeD, snow: $snow).padding(.bottom, 56) }

                if !hideRun, let tapped = tapped ?? currentPiste {
                    HStack {
                        Circle().fill(Color(Difficulty(tapped.d).color)).frame(width: 14, height: 14)
                        if nearby.count > 1, self.tapped != nil {
                            Menu(tapped.n) {
                                ForEach(nearby, id: \.n) { run in
                                    Button(run.n) { self.tapped = run }
                                }
                            }.bold()
                        } else if !tapped.n.isEmpty { Text(tapped.n).bold() }
                        Text(Difficulty(tapped.d).label).font(.subheadline)
                        Button("Fermer", systemImage: "xmark.circle.fill") { hideRun = true; self.tapped = nil }
                            .labelStyle(.iconOnly)
                    }
                    .padding(12)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.horizontal, 60).padding(.bottom, 90)
                }
            }
            .navigationTitle(resort?.name ?? String(localized: "Pistes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Autour de moi", systemImage: "location.viewfinder") {
                    browsing = false
                    tapped = nil
                    followPosition()
                    hideRun = false
                    recenter += 1
                }
                if let resort {
                    if resort.liftCount > 0 {
                        Button("Remontées mécaniques", systemImage: "cablecar") {
                            liftSelection = LiftSelection(resort: resort, index: nil)
                        }
                    }
                    Button("Webcams", systemImage: "web.camera") { webcams = resort }
                    Button(defaultID == resort.id ? String(localized: "Station par défaut") : String(localized: "Définir comme station par défaut"),
                           systemImage: defaultID == resort.id ? "star.fill" : "star") {
                        defaultID = defaultID == resort.id ? "" : resort.id
                    }
                }
            }
            .sheet(isPresented: $games) { CoursePicker(initial: resort, tapped: tapped) }
            .sheet(item: $exploration) { resort in
                ExplorationView(resort: resort, map: pistes.map(for: resort))
            }
            .sheet(item: $liftSelection) { selection in
                LiftDirectory(selection: selection, lifts: pistes.map(for: selection.resort).lifts)
            }
            .sheet(item: $webcams) { WebcamsView(resort: $0) }
            // En revenant dans l'appli, on suit de nouveau la position.
            .onChange(of: scenePhase) {
                if scenePhase == .background { browsing = false }
                if scenePhase == .active { followPosition() }
            }
            .onAppear {
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "previewExploration") {
                    exploration = resort
                    return
                }
                #endif
                recorder.startLocating()
                followPosition()
                if resort == nil, recorder.location == nil { column = .sidebar }
            }
            .onDisappear { recorder.stopLocating() }
            .onChange(of: recorder.location) {
                followPosition()
                if column == .sidebar, !browsing, resort != nil, here != nil { column = .detail }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}

struct ResortList: View {
    @Environment(PisteStore.self) private var pistes
    @Environment(Recorder.self) private var recorder
    @State private var search = ""
    @State private var games = false
    let selected: String
    @Binding var favorite: String
    let select: (Resort) -> Void

    private var results: [Resort] {
        var list = pistes.resorts
        if !search.isEmpty {
            list = list.filter { $0.name.localizedStandardContains(search) || $0.region.localizedStandardContains(search) || $0.countryName.localizedStandardContains(search) }
        }
        if let here = recorder.location?.coordinate {
            list.sort { $0.distance(to: here) < $1.distance(to: here) }
        }
        // La station par défaut reste en tête.
        if search.isEmpty, let index = list.firstIndex(where: { $0.id == favorite }) {
            list.insert(list.remove(at: index), at: 0)
        }
        return list
    }

    var body: some View {
        List {
            Section {
                ForEach(results) { resort in
                    Button {
                        select(resort)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(resort.name).foregroundStyle(Color.primary)
                                Text("\(resort.locationLabel) · \(resort.runCount) tronçons · \(resort.liftCount) remontées")
                                    .font(.caption).foregroundStyle(Color.secondary)
                            }
                            Spacer()
                            if resort.id == favorite {
                                Image(systemName: "star.fill").foregroundStyle(.yellow)
                                    .accessibilityLabel("Station par défaut")
                            }
                            if resort.id == selected { Image(systemName: "checkmark") }
                        }
                    }
                    .swipeActions {
                        Button(resort.id == favorite ? String(localized: "Retirer") : String(localized: "Par défaut"), systemImage: "star") {
                            favorite = resort.id == favorite ? "" : resort.id
                        }
                        .tint(.yellow)
                    }
                }
            } footer: {
                Text(verbatim: Resort.attribution)
            }
        }
        .snowBackground()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Station, région ou pays")
        .navigationTitle("Stations")
        .toolbar { Button("Jouer", systemImage: "gamecontroller.fill") { games = true } }
        .sheet(isPresented: $games) { CoursePicker() }
    }
}
