import Foundation

/// Musique du jeu, composée pour Skiomigo et calculée sur l'appareil. Trois voix
/// et une batterie, comme sur une console des années 90. Boucle de 16 mesures.
enum SkiMusic {
    static let tempo = 144.0
    static let bars = 16
    // Croches en notes MIDI. 0 : silence, -1 : note tenue.
    private static let lead: [[Int]] = [
        [69,0,76,74,-1,72,74,76],[77,-1,76,72,-1,69,72,74],[76,0,79,76,-1,74,72,74],[74,-1,71,67,-1,71,74,-1],
        [69,0,76,74,-1,72,74,76],[77,-1,79,81,-1,79,77,76],[74,0,79,77,-1,76,74,71],[76,-1,-1,0,68,71,76,0],
        [81,-1,77,72,77,-1,81,-1],[83,-1,79,74,79,-1,83,-1],[84,83,81,76,81,-1,84,-1],[83,81,79,76,-1,74,72,-1],
        [81,-1,77,72,77,-1,81,-1],[83,-1,79,83,86,-1,83,-1],[88,-1,86,83,80,-1,83,86],[88,-1,-1,0,76,74,72,71]]
    // Basse et accord de chaque mesure.
    private static let chords: [(bass: Int, notes: [Int])] = [
        (45,[57,60,64]),(41,[57,60,65]),(48,[55,60,64]),(43,[55,59,62]),
        (45,[57,60,64]),(41,[57,60,65]),(43,[55,59,62]),(40,[56,59,64]),
        (41,[57,60,65]),(43,[55,59,62]),(45,[57,60,64]),(45,[57,60,64]),
        (41,[57,60,65]),(43,[55,59,62]),(40,[56,59,64]),(40,[56,59,64])]

    static func render(rate: Double = 44100) -> [Float] {
        let eighth = 30/tempo, total = Int((Double(bars*8)*eighth*rate).rounded())
        var out = [Float](repeating: 0,count: total)
        func pitch(_ note: Int) -> Double { 440*pow(2,Double(note-69)/12) }
        // Les fins de notes rebouclent au début : aucune coupure entre deux tours.
        func play(_ start: Double, _ length: Double, _ body: (Double) -> Double) {
            let from = Int(start*rate), count = Int(length*rate)
            out.withUnsafeMutableBufferPointer { buffer in
                for i in 0..<count { buffer[(from+i)%total] += Float(body(Double(i)/rate)) }
            }
        }
        func pulse(_ start: Double, _ length: Double, _ note: Int, _ width: Double, _ level: Double, decay: Double, vibrato: Double = 0) {
            let f = pitch(note)
            play(start,length) { t in
                let phase = f*t+(t > 0.12 ? vibrato*sin(2*Double.pi*5.6*t) : 0)
                let x = phase-floor(phase)
                // Arrondir les fronts limite les aigus métalliques.
                let edge = min(0.24,f*3.2/rate)
                let up = min(1,x/edge), down = min(1,max(0,(x-width)/edge))
                let wave = 2*(up-down)-2*width
                return wave*level*min(1,t/0.003)*min(1,(length-t)/0.012)*exp(-decay*t)
            }
        }
        var seed: UInt32 = 90210
        func noise() -> Double {
            seed = seed &* 1664525 &+ 1013904223
            return Double(seed >> 8)/8388608-1
        }
        for bar in 0..<bars {
            let at = Double(bar*8)*eighth, line = lead[bar], chord = chords[bar]
            for (i,note) in line.enumerated() where note > 0 {
                var held = 1
                while i+held < 8, line[i+held] == -1 { held += 1 }
                let length = Double(held)*eighth*0.94
                pulse(at+Double(i)*eighth,length,note,0.25,0.115,decay: 1.3,vibrato: held > 1 ? 0.035 : 0)
                // Écho discret une croche pointée plus tard.
                pulse(at+(Double(i)+1.5)*eighth,length*0.8,note,0.125,0.032,decay: 2.4)
            }
            for i in 0..<16 {
                let note = chord.notes[[0,1,2,1][i%4]]+(i%8 > 3 ? 12 : 0)
                pulse(at+Double(i)*eighth/2,eighth*0.42,note,0.5,0.028,decay: 9)
            }
            for i in 0..<8 {
                let f = pitch(chord.bass+(i%2 == 1 ? 12 : 0)), length = eighth*0.86
                play(at+Double(i)*eighth,length) { t in
                    let x = f*t-floor(f*t)
                    return (4*abs(x-0.5)-1)*0.2*min(1,t/0.004)*min(1,(length-t)/0.015)
                }
            }
            for beat in 0..<4 {
                let start = at+Double(beat*2)*eighth
                play(start,0.16) { t in sin(2*Double.pi*(48*t+7.5*(1-exp(-t*28))))*0.34*exp(-t*17)*min(1,t/0.002) }
                if beat % 2 == 1 { play(start,0.15) { t in (noise()*0.13+sin(2*Double.pi*185*t)*0.09)*exp(-t*24)*min(1,t/0.001) } }
                var last = 0.0
                play(start+eighth,0.05) { t in
                    let n = noise()
                    defer { last = n }
                    return (n-last)*0.045*exp(-t*75)
                }
            }
            // Relance de caisse claire en fin de phrase.
            if bar % 8 == 7 {
                for i in 0..<4 { play(at+(6+Double(i)*0.5)*eighth,0.09) { t in noise()*(0.07+0.02*Double(i))*exp(-t*34) } }
            }
        }
        return out
    }
}

/// Bruit de la neige et du vent, échantillon par échantillon.
struct SnowVoice {
    struct Mix: Equatable {
        // Niveaux de 0 à 1, calculés depuis le mouvement.
        var wind: Float = 0, glide: Float = 0, carve: Float = 0, scrape: Float = 0
        var tone: Float = 0, chimes = 0
        var thud: Float = 0, thuds = 0
        var falls = 0
        // Dameuse : régime et charge du moteur.
        var motor: Float = 0, strain: Float = 0
    }
    /// Filtre passe-bande à variables d'état.
    private struct Band {
        var low: Float = 0, mid: Float = 0
        mutating func next(_ x: Float, _ f: Float, _ q: Float) -> Float {
            low += f*mid
            mid += f*(x-low-q*mid)
            return mid
        }
    }
    private let rate: Float
    private var seed: UInt32 = 20261
    private var smooth = Mix()
    private var gustAir = Band(), sole = Band(), crisp = Band(), crunch = Band(), plough = Band(), puff = Band()
    private var gust: Float = 0, flutter: Float = 0
    private var grain: Float = 0, grit: Float = 0
    private var phase: Float = 0, chime: Float = 0, chimes = 0
    private var boom: Float = 0, boomPhase: Float = 0, thuds = 0
    private var crank: Float = 0
    private var tumble: Float = 0, falls = 0, knock: Float = 0

    init(rate: Float) { self.rate = rate }

    private mutating func noise() -> Float {
        seed = seed &* 1664525 &+ 1013904223
        return Float(seed >> 8)/8388608-1
    }

    mutating func next(_ mix: Mix) -> Float {
        if mix.chimes != chimes { chimes = mix.chimes; chime = 0.17; phase = 0 }
        if mix.thuds != thuds { thuds = mix.thuds; boom = max(boom,mix.thud); boomPhase = 0 }
        if mix.falls != falls { falls = mix.falls; tumble = 1; knock = 0; boom = 0.9; boomPhase = 0 }
        smooth.wind += (mix.wind-smooth.wind)*0.0002
        smooth.glide += (mix.glide-smooth.glide)*0.0008
        smooth.carve += (mix.carve-smooth.carve)*0.0012
        smooth.scrape += (mix.scrape-smooth.scrape)*0.0012
        let n = noise(), k = 2*Float.pi/rate
        gust += 0.23/rate
        if gust > 1 { gust -= 1 }
        // Vent : grave, plus clair avec la vitesse.
        let wind = gustAir.next(n,k*(260+520*smooth.wind),0.9)*smooth.wind*(0.5+0.12*sin(2*Float.pi*gust))
        // Semelle : souffle feutré, irrégulier comme la neige damée.
        flutter += (noise()-flutter)*0.0016
        let glide = sole.next(n,k*(1250+900*smooth.glide),1.1)*smooth.glide*(0.3+3.4*abs(flutter))
        // Carre : grains de glace serrés, plus nombreux quand l'appui augmente.
        if abs(noise()) > 1-0.011*(0.25+smooth.carve) { grain = 0.45+0.55*abs(noise()) }
        grain *= 0.9935
        grit += (grain-grit)*0.06
        let carve = (crisp.next(n,k*4300,0.75)*0.5+crunch.next(n,k*2300,0.6)*0.65)*smooth.carve*(0.07+0.66*grit)
        // Freinage : neige raclée, plus sourde.
        let scrape = plough.next(n,k*880,0.7)*smooth.scrape*(0.26+0.52*grit)
        // Réception : choc sourd et paquet de neige.
        boom *= 0.99983
        boomPhase += (52+46*boom)/rate
        if boomPhase > 1 { boomPhase -= 1 }
        var hit = sin(2*Float.pi*boomPhase)*boom*boom*0.5
        // Chute : plusieurs chocs rapprochés dans la neige.
        if tumble > 0 {
            tumble = max(0,tumble-1/(2*rate))
            knock += 1/rate
            if knock > 0.27+0.2*(1-tumble), tumble > 0.25 { knock = 0; boom = max(boom,0.75*tumble); boomPhase = 0 }
        }
        hit += puff.next(n,k*(620+500*tumble),0.9)*(boom*boom*0.75+tumble*tumble*0.8)
        phase += mix.tone/rate
        if phase > 1 { phase -= 1 }
        chime *= 0.99985
        let signal = sin(2*Float.pi*phase)*chime
        var diesel: Float = 0
        smooth.motor += (mix.motor-smooth.motor)*0.00009
        smooth.strain += (mix.strain-smooth.strain)*0.00015
        if smooth.motor > 0.001 {
            // Six cylindres : grondement grave, plus dur quand le moteur peine.
            crank += (21+34*smooth.motor)/rate
            // Deux tours : les harmoniques en 1,5 restent continues.
            if crank > 2 { crank -= 2 }
            let a = 2*Float.pi*crank
            let pulse = sin(a*3)+0.55*sin(a*6+0.7)+0.35*sin(a*1.5)+0.28*sin(a*9+1.9)+0.16*sin(a*12)
            diesel = pulse*(0.055+0.075*smooth.strain)*(0.9+0.1*n)
        }
        let sum = wind+glide+carve+scrape+hit+signal+diesel
        // Écrêtage doux.
        return sum/(1+abs(sum)*0.45)
    }
}
