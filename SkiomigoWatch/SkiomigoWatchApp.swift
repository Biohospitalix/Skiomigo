import HealthKit
import SwiftUI
import WatchKit

@main
struct SkiomigoWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate
    @State private var controller = WatchController()
    var body: some Scene {
        WindowGroup {
            WatchView().environment(controller).tint(Alpine.lime)
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {}
}

struct WatchView: View {
    @Environment(WatchController.self) private var controller
    @Environment(\.scenePhase) private var scene
    @Environment(\.isLuminanceReduced) private var dim
    @State private var confirmingStop = false
    @State private var summary = false
    private var recorder: Recorder { controller.recorder }
    private var link: LiveLink { controller.link }
    private var store: SessionStore { controller.store }

    var body: some View {
        Group {
            if recorder.isRecording || link.mirrored != nil {
                TabView {
                    TimelineView(.periodic(from: .now, by: dim ? 60 : 1)) { moment in
                        dashboard(moment.date)
                    }
                    details(link.mirrored?.stats ?? recorder.stats)
                    TimelineView(.periodic(from: .now, by: 5)) { moment in VStack {
                        Text(Alpine.clock(link.mirrored?.stats.duration ?? recorder.stats.duration)).monospacedDigit()
                        Button(link.mirrored == nil ? String(localized: "Terminer") : String(localized: "Terminer sur l'iPhone"), role: .destructive) {
                            confirmingStop = true
                        }.controlSize(.large).disabled(link.stopping)
                        // L'iPhone ne répond plus : ne pas bloquer la montre.
                        if link.isLost(at: moment.date) {
                            Button("Démarrer sur la montre") {
                                link.forgetRemote()
                                controller.start()
                            }.disabled(controller.starting || link.stopping)
                        }
                    } }
                }.tabViewStyle(.verticalPage)
            } else {
                ScrollView {
                    VStack(spacing: 9) {
                        Image("SkiomigoMark").resizable().scaledToFit().frame(width: 52, height: 40).foregroundStyle(Alpine.lime).accessibilityHidden(true)
                        Text(verbatim: "Skiomigo").font(.title3.weight(.black)).italic().foregroundStyle(Alpine.ivory)
                        Button {
                            if store.pending != nil { retry() } else { controller.start() }
                        } label: {
                            if controller.starting { ProgressView() }
                            else if store.pending != nil { Text("Réessayer") }
                            else { Label("Démarrer", systemImage: "play.fill") }
                        }
                        .controlSize(.large).buttonStyle(.borderedProminent).tint(Alpine.lime).foregroundStyle(Alpine.ink).bold()
                        .disabled(controller.starting || ((recorder.authorizationDenied || recorder.approximate) && store.pending == nil))
                        if link.isReachable {
                            Label("iPhone", systemImage: "iphone.radiowaves.left.and.right").font(.caption2)
                        }
                        if recorder.authorizationDenied {
                            Text("GPS refusé").foregroundStyle(.orange)
                            Text("Autorisez la localisation dans Réglages pour enregistrer vos sorties.").font(.caption2)
                        }
                        if recorder.approximate {
                            Text("Activez « Position exacte » dans Réglages pour enregistrer vos descentes.").font(.caption2)
                        }
                        if let last = store.sessions.first {
                            Button { summary = true } label: {
                                Text("Dernière : \(last.stats.runCount) descentes, \(Format.meters(last.stats.verticalDrop)) m").font(.caption2)
                            }.buttonStyle(.plain)
                        }
                        if store.sessions.contains(where: \.awaitingPhone) {
                            Button { link.flush() } label: { Label("Envoi en attente", systemImage: "arrow.triangle.2.circlepath").font(.caption2) }
                        }
                    }.frame(maxWidth: .infinity)
                }
            }
        }
        .background { if !dim { Alpine.ink.overlay { Relief() }.ignoresSafeArea() } }
        .confirmationDialog("Terminer la sortie ?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Terminer", role: .destructive) {
                if recorder.isRecording { controller.stop() } else { link.stopRemote() }
            }
        }
        .recordingAlerts(store, retry: retry)
        .onChange(of: scene) {
            if scene == .active { link.flush() }
            if scene == .background { recorder.checkpoint() }
        }
        .onChange(of: store.finished) { if store.finished != nil { summary = true; store.finished = nil } }
        .sheet(isPresented: $summary) {
            if let last = store.sessions.first {
                details(last.stats, last: true)
            }
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.bool(forKey: "mirror") {
                let lost = UserDefaults.standard.bool(forKey: "mirrorLost")
                link.simulate(LiveState(source: "iPhone", isRecording: true, startDate: .now.addingTimeInterval(-1380), date: .now.addingTimeInterval(lost ? -90 : 0), speed: 13.3, altitude: 2120, phase: .run, stats: SessionStats(duration: 1380, skiDistance: 7230, verticalDrop: 1240, runCount: 7), heartRate: 0), lost: lost)
            }
        }
        #endif
    }

    private func retry() {
        if let pending = store.pending, store.finish(pending) { link.flush() }
    }

    private func dashboard(_ date: Date) -> some View {
        let remote = link.mirrored
        let stats = remote?.stats ?? recorder.stats
        let stale = remote.map { date.timeIntervalSince($0.date) > 10 } ?? false
        let paused = remote?.isPaused ?? recorder.isPaused
        let valid = !stale && (remote.map { $0.validGPS != false } ?? recorder.hasFix(at: date))
        let phase = remote?.phase ?? recorder.phase
        let title: LocalizedStringKey = stale ? "Connexion perdue" : paused ? "En pause" : !valid ? "Recherche GPS…" : phase == .lift ? "Remontée" : phase == .run ? "Descente" : "Enregistrement"
        return VStack(spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: remote == nil ? "applewatch" : "iphone")
                Text(title)
            }.font(.caption2.bold()).foregroundStyle(valid && !paused ? Alpine.lime : .orange)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(!valid || dim ? "–" : Format.speed(paused ? 0 : remote?.speed ?? recorder.speed))
                    .font(.system(size: 66, weight: .black)).fontWidth(.condensed).italic().monospacedDigit()
                Text("km/h").font(.caption2.bold())
            }.accessibilityElement(children: .combine)
            HStack {
                Label("\(stats.runCount)", systemImage: "figure.skiing.downhill")
                Spacer()
                Text("↓ \(Format.meters(stats.verticalDrop)) m")
            }.font(.headline.bold())
            HStack {
                Text(Alpine.clock(stats.duration))
                if remote == nil && controller.heartRate > 0 {
                    Image(systemName: "heart.fill").foregroundStyle(.pink)
                    Text(String(Int(controller.heartRate)))
                }
            }.font(.caption2.monospacedDigit())
        }.padding(.horizontal, 6).lineLimit(1).minimumScaleFactor(0.55)
    }

    private func details(_ stats: SessionStats, last: Bool = false) -> some View {
        List {
            row("Descentes", String(stats.runCount))
            row("Dénivelé skié", "\(Format.meters(stats.verticalDrop)) m")
            row("Distance à ski", "\(Format.kilometers(stats.skiDistance)) km")
            row("Vitesse max", "\(Format.speed(stats.maxSpeed)) km/h")
            row("Vitesse moy.", "\(Format.speed(stats.averageSpeed)) km/h")
            if !last, let altitude = link.mirrored?.altitude ?? recorder.altitude { row("Altitude", "\(Format.meters(altitude)) m") }
            row("Calories", "\(Format.meters(!last && link.mirrored == nil && controller.calories > 0 ? controller.calories : stats.calories)) kcal")
            if !last && link.mirrored == nil { row("Pouls", controller.heartRate > 0 ? "\(Int(controller.heartRate)) bpm" : "–") }
            row("Durée", Alpine.clock(stats.duration))
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption2).foregroundStyle(Alpine.lime)
            Text(value).font(.title3.monospacedDigit())
        }.accessibilityElement(children: .combine)
    }
}
