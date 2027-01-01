import CoreLocation
import SwiftUI

enum PisteCredits {
    static let map = "© OpenStreetMap contributors (ODbL) · OpenSkiData / OpenSkiMap.org"
    static let sources = "Skimap.org · Who’s On First · © Mapterhorn"
    static let license = URL(string: "https://www.openstreetmap.org/copyright")!
    static let database = URL(string: "https://github.com/Biohospitalix/Skiomigo/tree/main/Skiomigo/Pistes")!
}

struct PistesView: View {
    var openTracker: (() -> Void)?
    @State private var local: Resort?
    @State private var checked: CLLocation?

    init(openTracker: (() -> Void)? = nil) {
        self.openTracker = openTracker
        var showStations = openTracker != nil
        #if DEBUG
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "demo") && (defaults.bool(forKey: "previewExploration") ||
            defaults.bool(forKey: "previewMap") || defaults.string(forKey: "previewLift") != nil) {
            showStations = false
        }
        #endif
        _column = State(initialValue: showStations ? .sidebar : .detail)
    }
    @State private var locating = false
    @Environment(PisteStore.self) private var pistes
    @Environment(Recorder.self) private var recorder
    @AppStorage("resort") private var resortID = ""
    @AppStorage("defaultResort") private var defaultID = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var games = false
    @State private var exploration: Resort?
    @State private var liftSelection: LiftSelection?
    @State private var webcams: Resort?
    @State private var column: NavigationSplitViewColumn
    @State private var tapped: MapFeature?
    @State private var nearby: [MapFeature] = []
    @State private var finding = false
    @State private var frameSelection = 0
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
        if openTracker != nil {
            if recorder.hasFix(at: Date()), let fix = recorder.location {
                if checked.map({ fix.distance(from: $0) >= 250 }) ?? true {
                    checked = fix
                    local = pistes.station(near: fix.coordinate, preferred: defaultID)
                    if !browsing, let local { resortID = local.id }
                }
            } else {
                checked = nil
                local = nil
            }
            if resort == nil { resortID = defaultID }
            return
        }
        guard !browsing, let found = pistes.automatic(at: recorder.location?.coordinate,
                                                      current: resortID, preferred: defaultID),
              found.id != resortID else { return }
        resortID = found.id
        tapped = nil
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            ResortList(local: local, checked: checked, selected: resortID, favorite: $defaultID, openTracker: openTracker) { selected in
                resortID = selected.id
                tapped = nil
                nearby = []
                hideRun = false
                browsing = true
                column = .detail
            }
        } detail: {
            ZStack(alignment: .bottom) {
                PisteMapView(map: resort.map { pistes.map(for: $0) }, mapID: resortID,
                             track: recorder.isRecording ? recorder.points : [],
                             focus: browsing ? nil : here, recenter: recenter,
                             threeD: threeD, snow: snow, highlight: hideRun ? nil : tapped?.path ?? currentPiste,
                             frameSelection: frameSelection) { coordinate, radius in
                    guard let resort else { return }
                    nearby = MapFeature.near(coordinate, radius: radius, plan: pistes.map(for: resort))
                    tapped = nearby.first
                    hideRun = tapped == nil
                    if tapped != nil { browsing = true }
                }
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .topLeading) {
                    if let resort {
                        HStack(spacing: 4) {
                            Button { finding = true } label: {
                                Image(systemName: "magnifyingglass").frame(width: 42, height: 44)
                            }.accessibilityLabel("Pistes et remontées")
                            Button { exploration = resort } label: {
                                Label("Exploration", systemImage: "flag.checkered").frame(minHeight: 44)
                            }
                            Button { games = true } label: {
                                Label("Jouer", systemImage: "gamecontroller.fill")
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .foregroundStyle(Alpine.ink).background(Alpine.lime, in: .capsule)
                            }
                        }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.72)
                            .padding(4).background(.regularMaterial, in: .capsule)
                            .padding(.leading, 10).padding(.trailing, 56).padding(.top, 10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    MapStyleButtons(threeD: $threeD, snow: $snow)
                        .padding(.bottom, hideRun || (tapped == nil && currentPiste == nil) ? 52 : 174)
                }
                if !hideRun, let resort,
                   let feature = tapped ?? currentPiste.map({ MapFeature(path: $0, index: -1, lift: false) }) {
                    MapFeatureCard(item: feature, nearby: tapped == nil ? [] : nearby,
                        select: { item in
                            browsing = true
                            tapped = item
                            frameSelection += 1
                        }, open: {
                            if feature.lift { liftSelection = LiftSelection(resort: resort, index: feature.index) }
                            else { tapped = feature; games = true }
                        }, close: {
                            hideRun = true
                            tapped = nil
                            nearby = []
                        })
                        .padding(.horizontal, 12).padding(.bottom, 14)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if resort != nil {
                    Link(destination: PisteCredits.license) {
                        Text(verbatim: PisteCredits.map + "\n" + PisteCredits.sources)
                            .font(.caption2).multilineTextAlignment(.center)
                            .foregroundStyle(.primary).padding(.vertical, 3)
                            .padding(.horizontal, 6).frame(maxWidth: .infinity)
                            .background(.regularMaterial)
                    }
                }
            }
            .navigationTitle(resort?.name ?? String(localized: "Pistes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let resort, resort.liftCount > 0 {
                    Button("Remontées mécaniques", systemImage: "cablecar") {
                        liftSelection = LiftSelection(resort: resort, index: nil)
                    }
                }
                Menu("Plan", systemImage: "ellipsis.circle") {
                    Button("Autour de moi", systemImage: "location.viewfinder") {
                        if !locating { recorder.startLocating(); locating = true }
                        checked = nil
                        browsing = false
                        tapped = nil
                        nearby = []
                        followPosition()
                        hideRun = false
                        recenter += 1
                    }
                    if let resort {
                        Button("Webcams", systemImage: "web.camera") { webcams = resort }
                        Button(defaultID == resort.id ? String(localized: "Station par défaut") : String(localized: "Définir comme station par défaut"),
                               systemImage: defaultID == resort.id ? "star.fill" : "star") {
                            defaultID = defaultID == resort.id ? "" : resort.id
                        }
                    }
                }
            }
            .sheet(isPresented: $finding) {
                if let resort {
                    PlanDirectory(plan: pistes.map(for: resort)) { item in
                        browsing = true
                        nearby = [item]
                        tapped = item
                        hideRun = false
                        frameSelection += 1
                    }
                }
            }
            .sheet(isPresented: $games) {
                CoursePicker(initial: resort, tapped: tapped?.lift == false ? tapped?.path : nil)
            }
            .sheet(item: $exploration) { resort in
                ExplorationView(resort: resort, map: pistes.map(for: resort))
            }
            .sheet(item: $liftSelection) { selection in
                LiftDirectory(selection: selection, lifts: pistes.map(for: selection.resort).lifts)
            }
            .sheet(item: $webcams) { WebcamsView(resort: $0) }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: resortID) {
            tapped = nil
            nearby = []
            hideRun = false
        }
        .onChange(of: defaultID) { checked = nil; followPosition() }
        .onChange(of: scenePhase) {
            if scenePhase == .background { browsing = false; checked = nil }
            if scenePhase == .active { followPosition() }
        }
        .onAppear {
            #if DEBUG
            let defaults = UserDefaults.standard
            if defaults.bool(forKey: "demo"), let resort {
                if defaults.bool(forKey: "previewExploration") {
                    exploration = resort
                    return
                }
                if let name = defaults.string(forKey: "previewLift") {
                    let lifts = pistes.map(for: resort).lifts
                    liftSelection = LiftSelection(resort: resort, index: lifts.firstIndex { $0.n == name })
                    return
                }
                if defaults.bool(forKey: "previewMap") {
                    if let name = defaults.string(forKey: "previewPath"),
                       let item = MapFeature.contents(pistes.map(for: resort)).first(where: { $0.name == name }) {
                        tapped = item
                        nearby = [item]
                        frameSelection += 1
                    }
                    if defaults.bool(forKey: "previewDirectory") { finding = true }
                    return
                }
            }
            #endif
            if openTracker == nil && resort == nil { column = .sidebar }
            if !locating && (openTracker == nil || recorder.locationAuthorized) {
                recorder.startLocating()
                locating = true
            }
            followPosition()
        }
        .onDisappear {
            if locating { recorder.stopLocating(); locating = false }
        }
        .onChange(of: recorder.location) {
            followPosition()
            if openTracker == nil, column == .sidebar, !browsing, resort != nil, here != nil { column = .detail }
        }
    }
}

struct ResortList: View {
    @Environment(PisteStore.self) private var pistes
    @State private var search = ""
    @State private var country = ""
    @State private var play: Resort?
    @State private var lifts: LiftSelection?
    let local: Resort?
    let checked: CLLocation?
    let selected: String
    @Binding var favorite: String
    let openTracker: (() -> Void)?
    let select: (Resort) -> Void

    private var featured: Resort? {
        local ?? pistes.resorts.first { $0.id == selected }
            ?? pistes.resorts.first { $0.id == favorite }
            ?? pistes.resorts.first { $0.id == "775634f8f5f5b072" }
    }

    private func spotlight(_ r: Resort) -> some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Button { select(r) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Wordmark().font(.headline).foregroundStyle(Alpine.lime)
                            Spacer()
                            if local != nil { Label("Autour de moi", systemImage: "location.fill").font(.caption.bold()) }
                        }
                        Text(r.name).font(.title.bold()).multilineTextAlignment(.leading)
                        Text(verbatim: r.locationLabel).font(.subheadline)
                    }.contentShape(Rectangle())
                }
                HStack(spacing: 8) {
                    Button { select(r) } label: { action("Plan", "map.fill") }
                    if r.liftCount > 0 {
                        Button { lifts = LiftSelection(resort: r, index: nil) } label: { action("Remontées", "cablecar") }
                    }
                }
            }.foregroundStyle(.white).padding(14)
                .background {
                    LinearGradient(colors: [Alpine.ink.opacity(0.8), Alpine.ink.opacity(0.36)],
                                   startPoint: .leading, endPoint: .trailing)
                        .background { Image("AlpinePoster").resizable().scaledToFill() }
                }.clipShape(.rect(cornerRadius: 20))
            Button { play = r } label: { GameBanner(station: String(localized: "Course ou ski libre")) }
            if let openTracker, local != nil {
                Button(action: openTracker) {
                    Label("Suivi GPS", systemImage: "figure.skiing.downhill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .background(Alpine.lime, in: .rect(cornerRadius: 16)).foregroundStyle(Alpine.ink)
                }
            }
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func action(_ label: LocalizedStringKey, _ symbol: String) -> some View {
        Label(label, systemImage: symbol)
            .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(Alpine.ink)
            .background(Alpine.ivory.opacity(0.95), in: .rect(cornerRadius: 13))
    }

    var body: some View {
        ResortBrowser(query: $search, country: $country, favorite: $favorite,
                      position: local == nil ? nil : checked,
                      openLifts: { lifts = LiftSelection(resort: $0, index: nil) }, select: select) {
            if let featured { spotlight(featured) }
        }
        .navigationTitle("Stations")
        .sheet(item:$play) { CoursePicker(initial:$0) }
        .sheet(item:$lifts) { item in
            LiftDirectory(selection:item, lifts:pistes.map(for:item.resort).lifts)
        }
    }
}
