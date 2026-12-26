import Foundation
import Observation

/// Les traces complètes restent sur disque. Le cache des résumés est reconstructible.
struct SessionSummary: Codable, Identifiable {
    let id: UUID
    let startDate: Date
    let source: String
    let stats: SessionStats
    let first: TrackPoint?
    let weather: Weather?
    let awaitingPhone: Bool
    let profile: [Double]
    // Un ancien résumé sans version doit être reconstruit depuis le fichier GPS.
    static let currentVersion = 2
    let calculationVersion: Int
    init(_ session: SkiSession) {
        calculationVersion = Self.currentVersion
        id = session.id
        startDate = session.startDate
        source = session.source
        stats = session.stats
        first = session.points.first
        awaitingPhone = session.awaitingPhone == true
        weather = session.weather
        profile = stride(from: 0, to: session.points.count, by: max(1, session.points.count / 70)).map { session.points[$0].alt }
    }
}

@Observable
final class SessionStore {
    private(set) var sessions: [SessionSummary] = []
    var issue: String?
    var pending: SkiSession?
    var syncing = Set<UUID>()
    var finished: UUID?
    private(set) var revision = 0
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let queue = DispatchQueue(label: "skiomigo.backup", qos: .utility)
    private var backupURL: URL { folder.appendingPathComponent("en-cours.json") }
    private func deleted(_ id: UUID) -> URL { index.appendingPathComponent(id.uuidString + ".deleted") }
    private var index: URL { folder.appendingPathComponent("index", isDirectory: true) }

    init(folder: URL = URL.documentsDirectory.appendingPathComponent("sorties", isDirectory: true)) {
        self.folder = folder
        do {
            try FileManager.default.createDirectory(at: index, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            for file in files where file.pathExtension == "json" {
                guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
                let cached = summaryURL(id)
                if let stamp = try? cached.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   let original = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   stamp >= original, let data = try? Data(contentsOf: cached),
                   let item = try? JSONDecoder().decode(SessionSummary.self, from: data), item.id == id,
                   item.calculationVersion == SessionSummary.currentVersion {
                    sessions.append(item)
                } else if let session = Self.read(file), session.id == id {
                    sessions.append(cache(session))
                } else { issue = String(localized: "Lecture impossible") }
            }
            sessions.sort { $0.startDate > $1.startDate }
            if FileManager.default.fileExists(atPath: backupURL.path) {
                guard let session = Self.read(backupURL) else { issue = String(localized: "Lecture impossible"); return }
                if original(session.id) != nil || save(session) {
                    clearBackup()
                } else { pending = session }
            }
        } catch { issue = error.localizedDescription }
    }

    private func summaryURL(_ id: UUID) -> URL { index.appendingPathComponent(id.uuidString) }
    private func cache(_ session: SkiSession) -> SessionSummary {
        let item = SessionSummary(session.forJournal())
        try? Self.write(item, to: summaryURL(session.id))
        return item
    }
    func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }
    func detail(_ id: UUID) -> SkiSession? {
        original(id)?.forJournal()
    }
    func original(_ id: UUID) -> SkiSession? {
        guard let item = Self.read(url(id)), item.id == id else { return nil }
        return item
    }
    func day(_ date: Date) -> [SkiSession] {
        sessions.filter { Calendar.current.isDate($0.startDate, inSameDayAs: date) }.compactMap { detail($0.id) }
    }
    @discardableResult func save(_ session: SkiSession) -> Bool {
        do {
            try Self.write(session, to: url(session.id))
            sessions.removeAll { $0.id == session.id }
            sessions.append(cache(session))
            sessions.sort { $0.startDate > $1.startDate }
            revision += 1
            return true
        } catch { issue = error.localizedDescription; return false }
    }
    func update(_ id: UUID, _ change: (inout SkiSession) -> Void) {
        guard var fresh = original(id) else { return }
        change(&fresh)
        save(fresh)
    }
    func delete(_ item: SessionSummary) {
        do {
            // Un accusé de réception perdu ne doit pas faire réapparaître une sortie supprimée.
            if item.source == "Apple Watch" {
                try Data().write(to: deleted(item.id), options: .atomic)
            }
            try FileManager.default.removeItem(at: url(item.id))
            try? FileManager.default.removeItem(at: summaryURL(item.id))
            sessions.removeAll { $0.id == item.id }
            revision += 1
        } catch { issue = error.localizedDescription }
    }
    func importFile(_ file: URL) -> UUID? {
        guard let session = Self.read(file) else { issue = String(localized: "Lecture impossible"); return nil }
        if FileManager.default.fileExists(atPath: deleted(session.id).path) { return session.id }
        if var existing = original(session.id) {
            if session.savedToHealth == true && existing.savedToHealth != true {
                existing.savedToHealth = true
                guard save(existing) else { return nil }
            }
            return session.id
        }
        var imported = session
        imported.awaitingPhone = false
        return save(imported) ? session.id : nil
    }
    func backup(_ session: SkiSession) {
        let target = backupURL
        queue.async {
            do { try Self.write(session, to: target) }
            catch { DispatchQueue.main.async { self.issue = error.localizedDescription } }
        }
    }
    func clearBackup() {
        let target = backupURL
        queue.sync {
            do { if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) } }
            catch { issue = error.localizedDescription }
        }
    }
    @discardableResult func finish(_ session: SkiSession) -> Bool {
        guard save(session) else {
            pending = session
            backup(session)
            return false
        }
        pending = nil
        clearBackup()
        finished = session.id
        return true
    }
    static func read(_ url: URL) -> SkiSession? {
        guard let data = try? Data(contentsOf: url), let session = try? JSONDecoder().decode(SkiSession.self, from: data),
              session.segments.allSatisfy({ $0.start >= 0 && $0.start <= $0.end && $0.end < session.points.count }) else { return nil }
        return session
    }
    private static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
