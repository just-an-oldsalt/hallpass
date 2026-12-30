import Foundation
import Darwin

/// Block alerts shared across DNS proxy and socket filter extension processes.
enum SharedAlertStore {
    private static let fileName = "local-alerts.json"
    private static let lockName = "local-alerts.lock"
    private static let capacity = 100

    private struct Persisted: Codable {
        var nextSequence: UInt64
        var alerts: [UserAlert]
    }

    private static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Hallpass.appGroup)
    }

    static func record(
        kind: UserAlert.Kind, title: String, subtitle: String, app: String? = nil, time: Date = Date()
    ) -> UInt64? {
        guard let dir = container else { return nil }
        return withFileLock(in: dir) {
            var state = readState(in: dir) ?? Persisted(nextSequence: 0, alerts: [])
            state.nextSequence += 1
            let alert = UserAlert(
                sequence: state.nextSequence, time: time, kind: kind, title: title, subtitle: subtitle, app: app)
            state.alerts.append(alert)
            if state.alerts.count > capacity {
                state.alerts.removeFirst(state.alerts.count - capacity)
            }
            writeState(state, in: dir)
            return state.nextSequence
        }
    }

    static func since(_ sequence: UInt64) -> AlertBatch? {
        guard let dir = container else { return nil }
        return withFileLock(in: dir) {
            let state = readState(in: dir) ?? Persisted(nextSequence: 0, alerts: [])
            let alerts = state.alerts.filter { $0.sequence > sequence }
            return AlertBatch(latestSequence: state.nextSequence, alerts: alerts)
        }
    }

    static func resetForTests() {
        guard let dir = container else { return }
        withFileLock(in: dir) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(fileName))
        }
    }

    private static func readState(in dir: URL) -> Persisted? {
        let url = dir.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Persisted.self, from: data)
    }

    private static func writeState(_ state: Persisted, in dir: URL) {
        let url = dir.appendingPathComponent(fileName)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func withFileLock<T>(in dir: URL, _ body: () -> T) -> T? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockURL = dir.appendingPathComponent(lockName)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { return nil }
        defer { _ = flock(fd, LOCK_UN) }
        return body()
    }
}