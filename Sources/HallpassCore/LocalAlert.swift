import Foundation
import Synchronization

/// A block or policy event for the menu bar agent and local notifications.
public struct UserAlert: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case dnsBlocked
        case dnsWouldBlock
        case socketBlocked
        case socketWouldBlock
        case denied
        case deniedWould
    }

    public var sequence: UInt64
    public var time: Date
    public var kind: Kind
    public var title: String
    public var subtitle: String
    public var app: String?
    public var ruleName: String?
    public var ruleSource: String?

    public var id: UInt64 { sequence }

    public init(
        sequence: UInt64, time: Date, kind: Kind, title: String, subtitle: String, app: String?,
        ruleName: String? = nil, ruleSource: String? = nil
    ) {
        self.sequence = sequence
        self.time = time
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.app = app.map { String($0.prefix(300)) }
        self.ruleName = ruleName.map { String($0.prefix(120)) }
        self.ruleSource = ruleSource.map { String($0.prefix(80)) }
    }
}

public struct AlertBatch: Codable, Sendable, Equatable {
    public var latestSequence: UInt64
    public var alerts: [UserAlert]

    public init(latestSequence: UInt64, alerts: [UserAlert]) {
        self.latestSequence = latestSequence
        self.alerts = alerts
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// Recent blocks for the Hallpass Agent. Not tied to `EventURL`.
public final class LocalAlertFeed: Sendable {
    public static let shared = LocalAlertFeed(persistSharedStore: true)

    private struct State {
        var nextSequence: UInt64 = 0
        var alerts: [UserAlert] = []
    }

    private let state = Mutex(State())
    public let capacity: Int

    private let persist: Bool

    public init(capacity: Int = 100, persistSharedStore: Bool = false) {
        self.capacity = max(capacity, 10)
        self.persist = persistSharedStore
    }

    @discardableResult
    public func record(
        kind: UserAlert.Kind, title: String, subtitle: String, app: String? = nil, time: Date = Date(),
        ruleName: String? = nil, ruleSource: String? = nil
    ) -> UInt64 {
        if persist, let sequence = SharedAlertStore.record(
            kind: kind, title: title, subtitle: subtitle, app: app, time: time,
            ruleName: ruleName, ruleSource: ruleSource) {
            return sequence
        }
        return state.withLock { s in
            s.nextSequence += 1
            let alert = UserAlert(
                sequence: s.nextSequence, time: time, kind: kind, title: title, subtitle: subtitle, app: app,
                ruleName: ruleName, ruleSource: ruleSource)
            s.alerts.append(alert)
            if s.alerts.count > capacity {
                s.alerts.removeFirst(s.alerts.count - capacity)
            }
            return s.nextSequence
        }
    }

    public func since(_ sequence: UInt64) -> AlertBatch {
        if persist {
            return SharedAlertStore.since(sequence) ?? AlertBatch(latestSequence: 0, alerts: [])
        }
        return state.withLock { s in
            let latest = s.nextSequence
            let alerts = s.alerts.filter { $0.sequence > sequence }
            return AlertBatch(latestSequence: latest, alerts: alerts)
        }
    }
}