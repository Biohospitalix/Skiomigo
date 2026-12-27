// Test du moteur sans simulateur : voir README.
import Foundation

var engine = SkiEngine()
var time = Date(timeIntervalSince1970: 0)
var alt = 1500.0, lat = 45.0

func go(seconds: Int, climb: Double, speed: Double) {
    for _ in 0..<seconds {
        time += 1
        alt += climb
        lat += speed / 111_195
        engine.add(TrackPoint(time: time, lat: lat, lon: 6.5, alt: alt, speed: speed))
    }
}

var failures = 0
func check(_ name: String, _ value: Double, _ expected: Double, _ tolerance: Double) {
    let ok = abs(value - expected) <= tolerance
    if !ok { failures += 1 }
    print("\(ok ? "OK " : "KO ") \(name) : \(value) (attendu \(expected) ± \(tolerance))")
}

// Deux cycles : remontée de 300 m, arrêt, descente de 300 m avec un pic GPS.
for _ in 0..<2 {
    go(seconds: 300, climb: 1, speed: 3)
    go(seconds: 60, climb: 0, speed: 0)
    go(seconds: 75, climb: -2, speed: 12)
    go(seconds: 1, climb: -2, speed: 60)
    go(seconds: 74, climb: -2, speed: 12)
}
let stats = engine.stats
check("descentes", Double(stats.runCount), 2, 0)
check("remontées", Double(stats.liftCount), 2, 0)
check("dénivelé", stats.verticalDrop, 600, 10)
check("montée", stats.ascent, 600, 10)
check("vitesse max (pic ignoré)", stats.maxSpeed, 12, 0.1)
check("vitesse moyenne", stats.averageSpeed, 12, 0.6)
check("distance à ski", stats.skiDistance, 3600, 150)

// Arrêts automatiques.
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
func at(_ hour: Int, _ minute: Int) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: hour, minute: minute))!
}
let settings = IdleSettings()
func yes(_ name: String, _ value: Bool) { check(name, value ? 1 : 0, 1, 0) }
yes("pas de pause à 4 min", !settings.shouldPause(idle: 240))
yes("pause après 5 min", settings.shouldPause(idle: 301))
yes("pas d'arrêt à midi après 20 min", !settings.shouldStop(idle: 1200, at: at(12, 0), calendar: calendar))
yes("arrêt à 16 h 45 après 15 min", settings.shouldStop(idle: 900, at: at(16, 45), calendar: calendar))
yes("arrêt après 1 h 30", settings.shouldStop(idle: 5400, at: at(12, 0), calendar: calendar))
var never = settings
(never.pauseAfter, never.lateIdle, never.maxIdle) = (0, 0, 0)
yes("jamais si désactivé", !never.shouldPause(idle: 1e5) && !never.shouldStop(idle: 1e5, at: at(18, 0), calendar: calendar))

var detector = IdleDetector(start: at(9, 0))
_ = detector.see(lat: 45, lon: 6.5, alt: 1500, accuracy: 8, time: at(9, 0))
yes("la gigue GPS n'est pas un mouvement", !detector.see(lat: 45.0002, lon: 6.5, alt: 1503, accuracy: 8, time: at(9, 1)))
yes("100 m est un mouvement", detector.see(lat: 45.001, lon: 6.5, alt: 1500, accuracy: 8, time: at(9, 2)))

// Pauses sautées : 10 minutes immobile entre deux descentes.
var track: [TrackPoint] = []
for i in 0..<900 {
    let moving = i < 120 || i >= 720
    let previous = track.last?.lat ?? 45
    track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(i)), lat: previous + (moving ? 0.0001 : 0), lon: 6.5, alt: 1500, speed: moving ? 11 : 0))
}
let pauses = Pauses.find(in: track)
check("une pause trouvée", Double(pauses.count), 1, 0)
check("durée de la pause", pauses.first.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0, 600, 10)

var paused = SkiEngine()
paused.add(TrackPoint(time: Date(timeIntervalSince1970: 0), lat: 45, lon: 6.5, alt: 1500, speed: 0))
paused.add(TrackPoint(time: Date(timeIntervalSince1970: 1000), lat: 45, lon: 6.5, alt: 1500, speed: 0))
paused.addPause(900)
check("durée sans la pause", paused.stats.duration, 100, 0)
var spike = SkiEngine()
let origin = TrackPoint(time: at(9, 0), lat: 45, lon: 6, alt: 2000, speed: 8)
spike.add(origin)
var bad = origin
bad.lat = 46
bad.time += 1
spike.add(bad)
bad.lat = .nan
spike.add(bad)
yes("positions impossibles ignorées", spike.points.count == 1)
bad.lat = 45.0001
bad.speed = 100
spike.add(bad)
yes("reprise après saut et vitesse aberrante", spike.points.count == 2 && spike.points.last?.speed == 0)
var noisy = SkiEngine()
for i in 0...100 {
    var point = origin
    point.time += Double(i)
    point.alt += Double(i) - (i == 42 ? 55 : 0)
    noisy.add(point)
}
yes("aucune descente fictive pendant une remontée avec pic GPS", noisy.stats.runCount == 0 && noisy.stats.verticalDrop == 0 && noisy.stats.ascent == 100)

// Altitude GPS imprécise au départ : attendre 30 s, puis enregistrer sans descente fictive.
func start(barometer: Bool, reliableAt: Int, seconds: Int) -> (SkiEngine, Int) {
    var filter = AltitudeFilter(), engine = SkiEngine(), kept = 0
    for i in 0..<seconds {
        // Vraie descente de 1 m/s depuis 2 000 m ; GPS imprécis décalé de 150 m et bruité.
        let truth = 2000 - Double(i), reliable = i >= reliableAt
        guard let reading = filter.value(gps: reliable ? truth : truth + 150 + (i % 2 == 0 ? 40 : -40),
                                         accuracy: reliable ? 5 : 80, relative: barometer ? -Double(i) : nil,
                                         previous: engine.currentAltitude, waited: Double(i)) else { continue }
        if reading.shift != 0 { engine.shiftAltitude(by: reading.shift) }
        engine.add(TrackPoint(time: origin.time + Double(i), lat: 45 + Double(i) * 1e-4, lon: 6, alt: reading.altitude, speed: 11))
        kept += 1
    }
    return (engine, kept)
}
let quick = start(barometer: true, reliableAt: 5, seconds: 100)
check("altitude fiable après 5 s : points gardés", Double(quick.1), 95, 0)
let late = start(barometer: true, reliableAt: 90, seconds: 200)
check("altitude tardive avec baromètre : points gardés", Double(late.1), 170, 0)
check("altitude tardive avec baromètre : dénivelé", late.0.stats.verticalDrop, 169, 1)
check("altitude tardive avec baromètre : altitude max recalée", late.0.stats.maxAltitude, 1970, 1)
yes("altitude tardive avec baromètre : une descente", late.0.stats.runCount == 1 && late.0.stats.liftCount == 0)
let bare = start(barometer: false, reliableAt: 90, seconds: 200)
check("altitude tardive sans baromètre : dénivelé depuis le recalage", bare.0.stats.verticalDrop, 109, 1)
yes("altitude tardive sans baromètre : pas de remontée fictive", bare.0.stats.runCount == 1 && bare.0.stats.liftCount == 0)
let unreliable = start(barometer: false, reliableAt: 999, seconds: 200)
yes("altitude jamais fiable : trace gardée sans dénivelé inventé", unreliable.1 == 170 && unreliable.0.stats.verticalDrop == 0 && unreliable.0.stats.ascent == 0)
exit(failures == 0 ? 0 : 1)
