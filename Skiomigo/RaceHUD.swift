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
                Text(verbatim:"\(Int(speed*3.6))").font(.system(size:32,weight:.black,design:.rounded))
                Text(verbatim:"km/h").font(.caption.bold())
            }.modifier(SnowPill())
            Spacer()
            HStack(alignment:.bottom,spacing:8) {
                SlopeWedge(grade:round.grade).fill(tint).frame(width:34,height:25)
                Text(verbatim:"\(Int((max(0,round.grade)*100).rounded())) %")
                    .font(.system(size:22,weight:.heavy,design:.rounded))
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
        content.padding(.horizontal,12).frame(height:44)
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

/// Durée, longueur et qualité du dernier saut.
struct LandingBadge: View {
    let landing: SkiRound.Landing
    var body: some View {
        VStack(spacing:2) {
            Text(verbatim:"+\(landing.points)").font(.system(size:40,weight:.black,design:.rounded)).foregroundStyle(Alpine.lime)
            Text(verbatim:String(format:"%.2f s · %.0f m",landing.air,landing.length)).font(.headline)
            HStack(spacing:8) {
                if landing.boosted { Label("Impulsion",systemImage:"arrow.up") }
                if landing.clean { Label("Réception propre",systemImage:"checkmark") }
            }.font(.caption.bold())
        }.monospacedDigit().padding(.horizontal,18).padding(.vertical,10)
            .background(Alpine.ink.opacity(0.8),in:RoundedRectangle(cornerRadius:20))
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
                        Text(event.title).font(.subheadline.bold()).padding(.horizontal,14).frame(minHeight:40)
                            .foregroundStyle(event == chosen ? Alpine.ink : .white)
                            .background(event == chosen ? Alpine.lime : .white.opacity(0.12),in:.capsule)
                    }.buttonStyle(.plain).accessibilityAddTraits(event == chosen ? .isSelected : [])
                }
            }
        }.scrollIndicators(.hidden).defaultScrollAnchor(.center,for:.alignment).fixedSize(horizontal:false,vertical:true)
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
