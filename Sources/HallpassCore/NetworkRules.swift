import CryptoKit
import Foundation
import Synchronization

/// Workshop-shaped network rule after JSON parse and normalization.
public struct NetworkRule: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case connection
        case dns
    }

    public enum Action: String, Sendable, Codable {
        case allow
        case deny
        case silent_deny
        case audit
    }

    public enum Direction: String, Sendable, Codable {
        case any
        case outgoing
        case incoming
    }

    public enum DNSResponse: String, Sendable, Codable {
        case nxdomain
        case nodata
    }

    public let id: UInt64
    public let name: String
    public let kind: Kind
    public let action: Action
    public let priority: Bool
    public let rank: Int
    public let direction: Direction
    public let processCDHashes: [String]
    public let processSigningIDs: [String]
    public let processTeamIDs: [String]
    public let remoteAddresses: [CIDRRule]
    public let remoteHostnames: [String]
    public let remoteDomains: [String]
    public let ports: [PortMatcher]
    public let protocols: [UInt8]
    public let dnsResponse: DNSResponse
    public let source: String

    public struct PortMatcher: Sendable, Equatable {
        public let low: UInt16
        public let high: UInt16
    }
}

public struct RuleDocument: Sendable, Equatable {
    public let version: Int
    public let rules: [NetworkRule]
    public let ignored: [String]

    public static let empty = RuleDocument(version: 1, rules: [], ignored: [])
}

/// JSON on disk (Hallpass rules document, Workshop-compatible subset).
public struct RuleDocumentJSON: Decodable, Sendable {
    public var version: Int?
    public var comment: String?
    public var rules: [RuleJSON]?

    public struct RuleJSON: Decodable, Sendable {
        public var name: String?
        public var kind: String?
        public var action: String?
        public var priority: Bool?
        public var rank: Int?
        public var direction: String?
        public var process_cd_hashes: [String]?
        public var process_signing_ids: [String]?
        public var process_team_ids: [String]?
        public var remote_addresses: [String]?
        public var remote_hostnames: [String]?
        public var remote_domains: [String]?
        public var ports: [String]?
        public var protocols: [Int]?
        public var dns_response: String?
    }
}

public enum RuleParse {
    public static let feedRank = 0
    public static let feedSource = "feed:threat"

    public static func parse(_ data: Data) -> RuleDocument {
        let decoder = JSONDecoder()
        guard let json = try? decoder.decode(RuleDocumentJSON.self, from: data) else {
            return .empty
        }
        var ignored: [String] = []
        var rules: [NetworkRule] = []
        var nextID: UInt64 = 1
        for raw in json.rules ?? [] {
            switch parseRule(raw, id: nextID, ignored: &ignored) {
            case .some(let rule):
                rules.append(rule)
                nextID += 1
            case .none:
                break
            }
        }
        let version = json.version ?? 1
        return RuleDocument(version: version, rules: rules, ignored: ignored)
    }

    private enum RuleOutcome {
        case ok(NetworkRule)
        case skip
    }

    private static func parseRule(_ raw: RuleDocumentJSON.RuleJSON, id: UInt64, ignored: inout [String]) -> NetworkRule? {
        guard let name = trimmed(raw.name), !name.isEmpty else {
            ignored.append("rule: missing name")
            return nil
        }
        let kind: NetworkRule.Kind
        switch raw.kind?.lowercased() ?? "connection" {
        case "connection", "": kind = .connection
        case "dns": kind = .dns
        default:
            ignored.append("\(name): unknown kind \(raw.kind ?? "")")
            return nil
        }
        guard let action = parseAction(raw.action) else {
            ignored.append("\(name): bad action")
            return nil
        }
        if raw.priority == true, raw.rank != nil {
            ignored.append("\(name): priority and rank are mutually exclusive; using priority")
        }
        let rank = raw.priority == true ? 0 : (raw.rank ?? 0)
        let priority = raw.priority == true
        let direction = parseDirection(raw.direction)
        let cd = raw.process_cd_hashes?.map(normalizeCDHash) ?? []
        let signing = raw.process_signing_ids?.compactMap(parseSigningID) ?? []
        let teams = raw.process_team_ids?.map { $0.uppercased() } ?? []
        var cidrs: [CIDRRule] = []
        for text in raw.remote_addresses ?? [] {
            if let c = CIDRRule.parse(text) { cidrs.append(c) }
            else { ignored.append("\(name): bad remote_address \(text)") }
        }
        let hostnames = (raw.remote_hostnames ?? []).compactMap { trimmed($0)?.lowercased() }
        let domains = (raw.remote_domains ?? []).compactMap { trimmed($0)?.lowercased() }
        var ports: [NetworkRule.PortMatcher] = []
        for text in raw.ports ?? [] {
            if let p = parsePort(text) { ports.append(p) }
            else { ignored.append("\(name): bad port \(text)") }
        }
        let protos: [UInt8] = (raw.protocols ?? []).compactMap { g in
            guard g >= 0, g <= 255 else {
                ignored.append("\(name): bad protocol \(g)")
                return nil
            }
            return UInt8(g)
        }
        let dnsResponse: NetworkRule.DNSResponse
        switch raw.dns_response?.lowercased() {
        case "nodata": dnsResponse = .nodata
        default: dnsResponse = .nxdomain
        }
        if kind == .connection {
            guard !(cd.isEmpty && signing.isEmpty && teams.isEmpty && cidrs.isEmpty && hostnames.isEmpty && domains.isEmpty) else {
                ignored.append("\(name): connection rule needs a process or remote matcher")
                return nil
            }
        } else {
            if !cd.isEmpty || !signing.isEmpty || !teams.isEmpty || !cidrs.isEmpty || !ports.isEmpty || !protos.isEmpty {
                ignored.append("\(name): DNS rule ignores process/address/port fields")
            }
            guard !hostnames.isEmpty || !domains.isEmpty else {
                ignored.append("\(name): DNS rule needs a hostname or domain")
                return nil
            }
        }
        return NetworkRule(
            id: id, name: name, kind: kind, action: action, priority: priority, rank: rank,
            direction: direction, processCDHashes: cd, processSigningIDs: signing, processTeamIDs: teams,
            remoteAddresses: cidrs, remoteHostnames: hostnames, remoteDomains: domains, ports: ports,
            protocols: protos, dnsResponse: dnsResponse, source: "mdm")
    }

    private static func parseAction(_ text: String?) -> NetworkRule.Action? {
        switch text?.lowercased() {
        case "allow": return .allow
        case "deny": return .deny
        case "silent_deny", "silentdeny", "silent-deny": return .silent_deny
        case "audit": return .audit
        default: return nil
        }
    }

    private static func parseDirection(_ text: String?) -> NetworkRule.Direction {
        switch text?.lowercased() {
        case "incoming": return .incoming
        case "outgoing": return .outgoing
        default: return .any
        }
    }

    private static func parseSigningID(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains(":") else { return nil }
        return t
    }

    private static func normalizeCDHash(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func parsePort(_ text: String) -> NetworkRule.PortMatcher? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dash = t.firstIndex(of: "-") {
            let low = UInt16(t[..<dash])
            let high = UInt16(t[t.index(after: dash)...])
            guard let low, let high, low >= 1, high <= 65535, low <= high else { return nil }
            return .init(low: low, high: high)
        }
        guard let p = UInt16(t), p >= 1, p <= 65535 else { return nil }
        return .init(low: p, high: p)
    }

    private static func trimmed(_ text: String?) -> String? {
        guard let text else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

public enum RulesUpdate {
    public enum Outcome: Sendable, Equatable {
        case unchanged
        case accept(RuleDocument, sha256: [UInt8])
        case reject(ListUpdate.Rejection)
    }

    public static func evaluate(
        status: Int, body: Data, expectedSHA256: String?, currentSHA256: [UInt8]?, maxBytes: Int
    ) -> Outcome {
        if status == 304 { return currentSHA256 == nil ? .reject(.httpStatus(304)) : .unchanged }
        guard status == 200 else { return .reject(.httpStatus(status)) }
        guard body.count <= maxBytes else { return .reject(.tooLarge(bytes: body.count, limit: maxBytes)) }
        let sha = Array(SHA256.hash(data: body))
        if let expectedSHA256 {
            guard let expected = ListUpdate.parseHash(expectedSHA256) else { return .reject(.badHashFile) }
            guard expected == sha else {
                return .reject(.hashMismatch(expected: ListUpdate.hex(expected), actual: ListUpdate.hex(sha)))
            }
        }
        if let currentSHA256, currentSHA256 == sha { return .unchanged }
        let document = RuleParse.parse(body)
        return .accept(document, sha256: sha)
    }
}

public final class RuleSetStore: Sendable {
    private let state = Mutex(RuleEvaluator())

    public init() {}

    public var evaluator: RuleEvaluator { state.withLock { $0 } }

    public func replaceCustom(_ document: RuleDocument) {
        let connection = document.rules.filter { $0.kind == .connection }
        let dns = document.rules.filter { $0.kind == .dns }
        state.withLock { $0 = RuleEvaluator(connectionRules: connection, dnsRules: dns) }
    }

    public func clearCustom() {
        state.withLock { $0 = RuleEvaluator() }
    }
}