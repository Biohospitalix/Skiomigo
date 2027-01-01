import SwiftUI

func raceTime(_ t: Double) -> String {
    let ticks = Int((t*100).rounded())
    return String(format:"%d:%02d.%02d",ticks/6000,ticks/100%60,ticks%100)
}

private func gapTime(_ t: Double) -> String {
    (t < 0 ? "−" : "+")+String(format:"%.2f",abs(t))
}

enum SkiGoal: String { case time, jumps }

func raceScore(_ points: Int) -> String { String(localized:"\(points) pts") }

struct RaceHUD: View {
    let course: SkiCourse
    let round: SkiRound
    let ghost: SkiGhost?
    let jumping: Bool
    let compact: Bool

    // Écart au meilleur temps, à la dernière porte franchie.
    private var gap: Double? {
        guard let ghost, let last = round.splits.last, round.splits.count <= ghost.splits.count else { return nil }
        return last-ghost.splits[round.splits.count-1]
    }

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Image(systemName:jumping ? "arrow.up.forward" : "stopwatch").foregroundStyle(Alpine.lime)
                Text(verbatim:jumping ? raceScore(round.points) : raceTime(round.total))
            }.font(.system(size:compact ? 18 : 22,weight:.heavy,design:.rounded))
            HStack(spacing:6) {
                if course.event != .free {
                    Image(systemName:"flag.fill").accessibilityLabel("Portes")
                    Text(verbatim:"\(round.score)/\(course.gates.count)")
                    if let hit = round.lastHit {
                        if hit { Image(systemName:"checkmark.circle.fill").foregroundStyle(Alpine.lime) }
                        else { Text(verbatim:jumping ? "−50" : "+3 s").foregroundStyle(.orange) }
                    }
                }
                if jumping {
                    Text(verbatim:"· "+raceTime(round.elapsed))
                } else if let gap {
                    Text(verbatim:gapTime(gap)).foregroundStyle(gap <= 0 ? Alpine.lime : .orange)
                }
            }.font(.caption.bold())
        }.monospacedDigit().padding(.horizontal,12).padding(.vertical,8)
            .background(Alpine.ink.opacity(0.72),in:RoundedRectangle(cornerRadius:16))
    }
}

/// Vitesse le long de la neige et pente, dessinée avec son angle réel.
struct SpeedPanel: View {
    let round: SkiRound
    let speed: Double

    var body: some View {
        HStack(alignment:.bottom) {
            HStack(alignment:.firstTextBaseline,spacing:3) {
                Text(verbatim:"\(Int(speed*3.6))").font(.system(size:28,weight:.black,design:.rounded))
                Text(verbatim:"km/h").font(.caption.bold())
                // Dire pourquoi la vitesse plafonne.
                if round.capped { Text("max \(Int(SkiRound.trainingSpeed*3.6+0.5))").font(.caption.bold()).foregroundStyle(.orange) }
            }.modifier(SnowPill())
            Spacer()
            HStack(alignment:.bottom,spacing:5) {
                SlopeWedge(grade:round.grade).fill(tint).frame(width:20,height:15)
                Text(verbatim:"\(Int((max(0,round.grade)*100).rounded())) %")
                    .font(.system(size:16,weight:.heavy,design:.rounded))
            }.modifier(SnowPill()).accessibilityElement().accessibilityLabel("Pente")
                .accessibilityValue(Text(verbatim:"\(Int((max(0,round.grade)*100).rounded())) %"))
        }.monospacedDigit()
    }

    private var tint: Color {
        round.grade < 0.25 ? .white : round.grade < 0.45 ? .orange : .red
    }
}

/// Fond sombre commun, lisible sur une neige en plein soleil.
private struct SnowPill: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal,10).frame(height:38)
            .background(Alpine.ink.opacity(0.72),in:RoundedRectangle(cornerRadius:16))
    }
}

private struct SlopeWedge: Shape {
    let grade: Double
    func path(in rect: CGRect) -> Path {
        let drop = min(rect.height,rect.width*max(0.03,grade))
        var path = Path()
        path.addLines([CGPoint(x:rect.minX,y:rect.maxY-drop),CGPoint(x:rect.maxX,y:rect.maxY),
                       CGPoint(x:rect.minX,y:rect.maxY)])
        path.closeSubpath()
        return path
    }
}

extension SkiMedal {
    var color: Color {
        switch self {
        case .gold: Color(red:1,green:0.8,blue:0.2)
        case .silver: Color(red:0.82,green:0.87,blue:0.93)
        case .bronze: Color(red:0.87,green:0.56,blue:0.33)
        }
    }
    var title: String {
        switch self {
        case .gold: String(localized:"Médaille d’or")
        case .silver: String(localized:"Médaille d’argent")
        case .bronze: String(localized:"Médaille de bronze")
        }
    }
}

struct MedalTargets: View {
    let reference: (time: Double,points: Int)
    let jumping: Bool

    private func label(_ medal: SkiMedal) -> String {
        jumping ? "\(medal.threshold(reference.points))" : raceTime(reference.time*medal.margin)
    }

    var body: some View {
        // Garder la place pendant le calcul pour ne pas faire sauter le panneau.
        HStack(spacing:16) {
            ForEach(SkiMedal.allCases,id:\.self) { medal in
                HStack(spacing:4) {
                    Image(systemName:"medal.fill").foregroundStyle(medal.color)
                    Text(verbatim:label(medal))
                }.accessibilityElement(children:.ignore).accessibilityLabel(medal.title)
                    .accessibilityValue(label(medal))
            }
        }.font(.caption.bold()).monospacedDigit().opacity(reference.time > 0 ? 1 : 0)
    }
}

/// Points, durée et qualité du dernier saut, sur une ligne.
struct LandingBadge: View {
    let landing: SkiRound.Landing
    private var figure: String? {
        let flip = landing.flips == 0 ? nil : landing.flips == 1 ? "Salto" : "Salto ×\(landing.flips)"
        let spin = landing.spins == 0 ? nil : "\(landing.spins*360)°"
        let parts = [flip,spin].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator:" + ")
    }
    var body: some View {
        HStack(spacing:6) {
            Text(verbatim:"+\(landing.points)").font(.headline.weight(.heavy)).foregroundStyle(Alpine.lime)
            if let figure { Text(verbatim:figure).font(.headline.weight(.heavy)) }
            Text(verbatim:String(format:"%.1f s · %.0f m",landing.air,landing.length)).font(.caption.bold())
            if landing.boosted { Image(systemName:"arrow.up").accessibilityLabel("Impulsion") }
            if landing.clean { Image(systemName:"checkmark").foregroundStyle(Alpine.lime).accessibilityLabel("Réception propre") }
        }.font(.caption.bold()).lineLimit(1).monospacedDigit().padding(.horizontal,12).padding(.vertical,6)
            .background(Alpine.ink.opacity(0.72),in:.capsule)
    }
}

/// Consigne du tutoriel. Une phrase, son avancement et de quoi passer.
struct LessonCard: View {
    let lesson: SkiLesson
    let mode: SkiControls.Mode
    let skip: () -> Void

    private var title: Text {
        switch lesson.step {
        case .carve: mode == .lanes ? Text("Changer de ligne") : Text("Virage carvé")
        case .schuss: Text("Virage en schuss")
        case .skid: Text("Virage dérapé")
        case .brake: Text("Freiner")
        case .trick: Text("Figure")
        case nil: Text("Bravo, à vous de jouer !")
        }
    }
    private var detail: Text? {
        switch lesson.step {
        case .carve:
            switch mode {
            case .arrows: Text("Tenez la flèche gauche, puis la droite. La vitesse reste.")
            case .slide, .stick: Text("Glissez le pouce à gauche, puis à droite. La vitesse reste.")
            case .tilt: Text("Penchez le téléphone à gauche, puis à droite. La vitesse reste.")
            case .lanes: Text("Balayez à gauche, puis à droite.")
            }
        case .schuss: mode == .stick ? Text("Gardez + appuyé et tournez doucement : le skieur reste groupé et file.") :
            Text("Tournez doucement, sans insister : le skieur reste groupé et file.")
        case .skid: mode.skid
        case .brake: mode.brake
        case .trick: Text("Prenez un tremplin. Dès que vous volez, appuyez à gauche ou à droite : 360 !")
        case nil: nil
        }
    }

    var body: some View {
        HStack(alignment:.center,spacing:10) {
            VStack(alignment:.leading,spacing:3) {
                title.font(.subheadline.weight(.heavy)).foregroundStyle(Alpine.lime)
                detail?.font(.footnote.bold()).fixedSize(horizontal:false,vertical:true)
                if !lesson.finished {
                    HStack(spacing:4) {
                        ForEach(lesson.steps.indices,id: \.self) { i in
                            ProgressView(value: i < lesson.index ? 1 : i == lesson.index ? min(1,lesson.progress) : 0).tint(Alpine.lime)
                        }
                    }.accessibilityHidden(true)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).allowsHitTesting(false)
            if !lesson.finished {
                Button("Passer",action:skip).font(.footnote.bold()).frame(minWidth:56,minHeight:44).background(.white.opacity(0.16),in:.capsule)
            }
        }.padding(.leading,12).padding(.trailing,8).padding(.vertical,8).frame(maxWidth:460)
            .background(Alpine.ink.opacity(0.74),in:.rect(cornerRadius:16))
    }
}

extension SkiStyle {
    var title: String {
        switch self {
        case .alpine: String(localized:"Alpin")
        case .telemark: String(localized:"Télémark")
        case .monoski: String(localized:"Monoski")
        case .snowboard: String(localized:"Surf")
        }
    }
    var symbol: String {
        switch self {
        case .alpine: "figure.skiing.downhill"
        case .telemark: "figure.skiing.crosscountry"
        case .monoski: "capsule.portrait.fill"
        case .snowboard: "figure.snowboarding"
        }
    }
}

extension SkiEvent {
    var title: String {
        switch self {
        case .free: String(localized:"Ski libre")
        case .slalom: String(localized:"Slalom")
        case .giant: String(localized:"Géant")
        case .superG: String(localized:"Super-G")
        case .downhill: String(localized:"Course de descente")
        }
    }
}

/// Uniquement les épreuves adaptées à la longueur et à la pente de la piste.
struct EventPicker: View {
    let events: [SkiEvent]
    let chosen: SkiEvent
    let select: (SkiEvent) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing:8) {
                ForEach(events,id:\.self) { event in
                    Button { select(event) } label: {
                        Text(event.title).font(.subheadline.bold()).padding(.horizontal,10).frame(minHeight:44)
                            .foregroundStyle(event == chosen ? Alpine.ink : .white)
                            .background(event == chosen ? Alpine.lime : .white.opacity(0.12),in:.capsule)
                    }.buttonStyle(.plain).accessibilityAddTraits(event == chosen ? .isSelected : [])
                }
            }
        }.scrollIndicators(.hidden).defaultScrollAnchor(.center,for:.alignment).fixedSize(horizontal:false,vertical:true)
    }
}

extension SkiSnow {
    var title: String {
        switch self {
        case .groomed: String(localized: "Damée")
        case .powder: String(localized: "Poudreuse")
        case .moguls: String(localized: "Bosses")
        }
    }
    var symbol: String {
        switch self {
        case .groomed: "line.3.horizontal"
        case .powder: "snowflake"
        case .moguls: "water.waves"
        }
    }
}

/// État de la neige, avant le choix de l'épreuve.
struct SnowPicker: View {
    let snows: [SkiSnow]
    let chosen: SkiSnow
    let select: (SkiSnow) -> Void
    var body: some View {
        HStack(spacing:6) {
            ForEach(snows,id:\.self) { snow in
                Button { select(snow) } label: {
                    Label(snow.title,systemImage:snow.symbol).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:40)
                        .foregroundStyle(snow == chosen ? Alpine.ink : .white)
                        .background(snow == chosen ? Alpine.lime : .white.opacity(0.12),in:.capsule)
                }.buttonStyle(.plain).accessibilityAddTraits(snow == chosen ? .isSelected : [])
            }
        }
    }
}

struct AvatarPicker: View {
    @Binding var avatar: SkiStyle
    var body: some View {
        HStack(spacing:8) {
            ForEach(SkiStyle.allCases,id:\.self) { style in
                let chosen = style == avatar
                Button { avatar = style } label: {
                    VStack(spacing:4) {
                        Image(systemName:style.symbol).font(.title2).frame(height:28)
                        Text(style.title).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth:.infinity,minHeight:62)
                        .foregroundStyle(chosen ? Alpine.ink : .white)
                        .background(chosen ? Alpine.lime : .white.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

struct FinishPanel: View {
    let course: SkiCourse
    let round: SkiRound
    let reference: (time: Double,points: Int)
    let jumping: Bool
    let personalBest: Bool
    let previous: Double?

    var body: some View {
        let medal = jumping ? SkiMedal.earned(points:round.points,reference:reference.points) :
            SkiMedal.earned(round.total,reference:reference.time)
        VStack(spacing:6) {
            if let medal {
                Label(medal.title,systemImage:"medal.fill").font(.headline).foregroundStyle(medal.color)
            }
            Text(verbatim:jumping ? raceScore(round.points) : raceTime(round.total))
                .font(.system(size:44,weight:.black,design:.rounded))
            HStack(spacing:12) {
                if let previous, !jumping {
                    Text(verbatim:gapTime(round.total-previous)).foregroundStyle(round.total < previous ? Alpine.lime : .orange)
                }
                if course.event == .free { Text("Ski libre") }
                else if round.clean { Text("Sans faute").foregroundStyle(Alpine.lime) }
                else { Label { Text(verbatim:jumping ? "\(round.missed) × −50" : "\(round.missed) × 3 s") } icon: { Image(systemName:"flag.slash.fill") }.foregroundStyle(.orange) }
                if round.falls > 0 { Label { Text(verbatim:"\(round.falls)") } icon: { Image(systemName:"figure.fall") }.foregroundStyle(.orange) }
                if course.jumps > 0 { Label { Text(verbatim:"\(round.jumps)") } icon: { Image(systemName:"arrow.up.forward") } }
                Label { Text(verbatim:"\(Int(round.top*3.6)) km/h") } icon: { Image(systemName:"gauge.with.needle.fill") }
            }.font(.subheadline.bold())
            if personalBest { Text("Nouveau record").font(.headline).foregroundStyle(Alpine.lime) }
            MedalTargets(reference:reference,jumping:jumping)
        }.monospacedDigit()
    }
}

// MARK: - Commandes et gestes

extension SkiControls.Mode {
    var title: Text {
        switch self {
        case .arrows: Text("Deux flèches")
        case .slide: Text("1 pouce")
        case .stick: Text("Joystick")
        case .tilt: Text("Inclinaison")
        case .lanes: Text("Arcade")
        }
    }
    var symbol: String {
        switch self {
        case .arrows: "arrow.left.arrow.right"
        case .slide: "hand.draw.fill"
        case .stick: "l.joystick.fill"
        case .tilt: "gyroscope"
        case .lanes: "arrow.triangle.branch"
        }
    }
    var summary: Text {
        switch self {
        case .arrows: Text("Un pouce de chaque côté de l’écran. Le plus simple pour commencer.")
        case .slide: Text("Posez un pouce n’importe où et glissez pour orienter les skis.")
        case .stick: Text("Pouce gauche pour orienter les skis, pouce droit sur − et +.")
        case .tilt: Text("Penchez le téléphone pour tourner. Votre tenue au départ sert de repère.")
        case .lanes: Text("Trois lignes, le skieur y va tout seul. Hors Top 10.")
        }
    }
    var faster: Text {
        self == .stick ? Text("Accélérer : tenez +, le skieur passe en schuss complet.") :
            Text("Accélérer : ne freinez pas et tournez doucement, le skieur file en schuss.")
    }
    var carve: Text {
        switch self {
        case .arrows: Text("Tenez une flèche. La courbe se serre et la vitesse reste.")
        case .slide, .stick: Text("Glissez le pouce d’un côté et tenez. La courbe se serre et la vitesse reste.")
        case .tilt: Text("Penchez le téléphone et tenez. La courbe se serre et la vitesse reste.")
        case .lanes: Text("Balayez ou touchez un côté.")
        }
    }
    var skid: Text {
        switch self {
        case .arrows: Text("Tenez une flèche, puis posez l’autre pouce : les skis partent en travers.")
        case .stick: Text("Tournez et appuyez sur − : les skis partent en travers.")
        case .tilt: Text("Penchez le téléphone et touchez l’écran : les skis partent en travers.")
        default: Text("Tournez et glissez vers le bas : les skis partent en travers.")
        }
    }
    var brake: Text {
        switch self {
        case .arrows: Text("Posez les deux pouces en même temps.")
        case .stick: Text("Tout droit, appuyez sur −.")
        case .tilt: Text("Tout droit, touchez l’écran.")
        default: Text("Tout droit, glissez vers le bas.")
        }
    }
}

struct ModePicker: View {
    @Binding var mode: SkiControls.Mode
    var body: some View {
        HStack(spacing:6) {
            ForEach(SkiControls.Mode.allCases.filter { $0 != .tilt || SkiMotion.available },id:\.self) { item in
                let chosen = item == mode
                Button { mode = item } label: {
                    VStack(spacing:4) {
                        Image(systemName:item.symbol).font(.headline).frame(height:22)
                        item.title.font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    }.padding(.horizontal,3).frame(maxWidth:.infinity,minHeight:54)
                        .foregroundStyle(chosen ? Alpine.ink : .white)
                        .background(chosen ? Alpine.lime : .white.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

/// Choix de la commande, et ce que chaque geste fait avec elle.
struct ControlsGuide: View {
    @Binding var mode: SkiControls.Mode
    @Binding var sensitivity: SkiControls.Sensitivity
    @Binding var training: Bool
    /// Descente en cours : l'entraînement vaut pour toute la descente.
    let locked: Bool
    let learn: () -> Void
    @Environment(\.dismiss) private var dismiss

    private func row(_ symbol: String,_ title: Text,_ detail: Text) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:symbol).font(.title3.bold()).foregroundStyle(Alpine.lime).frame(width:34)
            VStack(alignment:.leading,spacing:2) {
                title.font(.headline)
                detail.font(.subheadline).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.accessibilityElement(children:.combine)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    ModePicker(mode:$mode)
                    mode.summary.font(.subheadline.bold()).foregroundStyle(Alpine.lime)
                    row("gauge.with.dots.needle.67percent",Text("Aller plus vite"),mode.faster)
                    row("arrow.turn.up.right",mode == .lanes ? Text("Changer de ligne") : Text("Virage carvé"),mode.carve)
                    if mode != .lanes { row("wind",Text("Virage dérapé"),mode.skid) }
                    row("exclamationmark.octagon.fill",Text("Freiner"),mode.brake)
                    row("arrow.up.forward",Text("Sauter plus loin"),Text("Arrivez en schuss. Sur un tremplin ou juste avant une bosse, faites le geste de frein : c’est l’appel, il ne ralentit pas."))
                    row("arrow.trianglehead.2.clockwise.rotate.90",Text("Figure"),Text("En l’air, appuyez tôt : gauche ou droite pour un 360, geste de frein pour un salto."))
                    row("flag.fill",Text("Portes"),Text("Passez entre les fanions. En toucher un fait tomber, passer à côté coûte 3 s."))
                    Button("Essayer dans le tutoriel",systemImage:"graduationcap.fill",action:learn).font(.headline)
                        .frame(maxWidth:.infinity,minHeight:48).background(.white.opacity(0.14),in:.capsule)
                    if mode != .lanes {
                        VStack(alignment:.leading,spacing:6) {
                            Text("Sensibilité des virages").font(.subheadline.bold())
                            Picker("Sensibilité des virages",selection:$sensitivity) {
                                Text("Douce").tag(SkiControls.Sensitivity.soft)
                                Text("Normale").tag(SkiControls.Sensitivity.normal)
                                Text("Directe").tag(SkiControls.Sensitivity.direct)
                            }.pickerStyle(.segmented)
                        }
                    }
                    Toggle("Entraînement",isOn:$training).font(.subheadline.bold()).tint(.green).disabled(locked)
                    Text("Entraînement : vitesse limitée, piquets sans chute, hors Top 10.").font(.footnote).foregroundStyle(.white.opacity(0.7))
                }.padding(16).frame(maxWidth:620).frame(maxWidth:.infinity)
            }.background(Alpine.ink.ignoresSafeArea()).foregroundStyle(.white)
                .navigationTitle("Commandes et gestes").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("OK") { dismiss() }.bold() } }
        }.preferredColorScheme(.dark).tint(Alpine.lime)
    }
}
