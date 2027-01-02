import Foundation
import Synchronization

/// Block alerts shared across DNS proxy and socket filter extension processes.
enum SharedAlertStore {
    private static let defaultsKey = "hallpass.localAlerts.v1"
    private static let capacity = 100
    private static let lock = Mutex(())

    private struct Persisted: Codable {
        var nextSequence: UInt64
        var alerts: [UserAlert]
    }

    static func record(
        kind: UserAlert.Kind, title: String, subtitle: String, app: String? = nil, time: Date = Date(),
        ruleName: String? = nil, ruleSource: String? = nil
    ) -> UInt64? {
        guard let defaults = AppGroupSuite.defaults() else { return nil }
        return lock.withLock { _ in
            var state = load(from: defaults)
            state.nextSequence += 1
            let alert = UserAlert(
                sequence: state.nextSequence, time: time, kind: kind, title: title, subtitle: subtitle, app: app,
                ruleName: ruleName, ruleSource: ruleSource)
            state.alerts.append(alert)
            if state.alerts.count > capacity {
                state.alerts.removeFirst(state.alerts.count - capacity)
            }
            store(state, in: defaults)
            return state.nextSequence
        }
    }

    static func since(_ sequence: UInt64) -> AlertBatch? {
        guard let defaults = AppGroupSuite.defaults() else { return nil }
        return lock.withLock { _ in
            let state = load(from: defaults)
            let alerts = state.alerts.filter { $0.sequence > sequence }
            return AlertBatch(latestSequence: state.nextSequence, alerts: alerts)
        }
    }

    static func resetForTests() {
        AppGroupSuite.defaults()?.removeObject(forKey: defaultsKey)
    }

    private static func load(from defaults: UserDefaults) -> Persisted {
        guard let data = defaults.data(forKey: defaultsKey) else {
            return Persisted(nextSequence: 0, alerts: [])
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Persisted.self, from: data)) ?? Persisted(nextSequence: 0, alerts: [])
    }

    private static func store(_ state: Persisted, in defaults: UserDefaults) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}