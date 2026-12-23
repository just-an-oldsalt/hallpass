import Foundation

public struct ConnectionEvent: Sendable, Equatable {
    public var remoteIPv4: UInt32?
    public var remoteHostname: String?
    public var port: UInt16
    public var protocolNumber: UInt8
    public var direction: SocketFilter.Direction
    public var signingID: String?
    public var teamID: String?
    public var cdHash: String?
    public var feedBlocksIPv4: Bool

    public init(
        remoteIPv4: UInt32?, remoteHostname: String? = nil, port: UInt16, protocolNumber: UInt8,
        direction: SocketFilter.Direction, signingID: String?, teamID: String? = nil, cdHash: String? = nil,
        feedBlocksIPv4: Bool
    ) {
        self.remoteIPv4 = remoteIPv4
        self.remoteHostname = remoteHostname?.lowercased()
        self.port = port
        self.protocolNumber = protocolNumber
        self.direction = direction
        self.signingID = signingID
        self.teamID = teamID
        self.cdHash = cdHash
        self.feedBlocksIPv4 = feedBlocksIPv4
    }
}

public struct DNSEvent: Sendable, Equatable {
    public var qname: String
    public var feedWouldBlock: Bool
    public var feedRuleLabel: String?

    public init(qname: String, feedWouldBlock: Bool, feedRuleLabel: String? = nil) {
        self.qname = qname.lowercased()
        self.feedWouldBlock = feedWouldBlock
        self.feedRuleLabel = feedRuleLabel
    }
}

public struct RuleVerdict: Sendable, Equatable {
    public var action: NetworkRule.Action
    public var ruleName: String
    public var ruleSource: String
    public var wouldEnforce: Bool
}

public struct RuleEvaluator: Sendable, Equatable {
    public let connectionRules: [NetworkRule]
    public let dnsRules: [NetworkRule]

    public init(connectionRules: [NetworkRule] = [], dnsRules: [NetworkRule] = []) {
        self.connectionRules = connectionRules
        self.dnsRules = dnsRules
    }

    public func connection(_ event: ConnectionEvent, monitorOnly: Bool) -> RuleVerdict? {
        var matches: [NetworkRule] = connectionRules.filter { matchesConnection($0, event) }
        if let feed = implicitFeedConnectionRule(when: event.feedBlocksIPv4, event: event) {
            matches.append(feed)
        }
        guard let winner = matches.max(by: { precedence($0, $1, event: event) }) else { return nil }
        return applyMonitor(remap(winner), monitorOnly: monitorOnly)
    }

    public func dns(_ event: DNSEvent, monitorOnly: Bool) -> RuleVerdict? {
        var matches = dnsRules.filter { matchesDNS($0, event.qname) }
        if event.feedWouldBlock {
            matches.append(implicitFeedDNSRule(label: event.feedRuleLabel ?? "feed"))
        }
        guard let winner = matches.max(by: { precedenceDNS($0, $1, qname: event.qname) }) else { return nil }
        return applyMonitor(remap(winner), monitorOnly: monitorOnly)
    }

    private func remap(_ rule: NetworkRule) -> RuleVerdict {
        RuleVerdict(action: rule.action, ruleName: rule.name, ruleSource: rule.source, wouldEnforce: rule.action != .allow && rule.action != .audit)
    }

    private func applyMonitor(_ verdict: RuleVerdict, monitorOnly: Bool) -> RuleVerdict {
        guard monitorOnly, verdict.wouldEnforce else { return verdict }
        return RuleVerdict(action: .audit, ruleName: verdict.ruleName, ruleSource: verdict.ruleSource, wouldEnforce: true)
    }

    private func implicitFeedConnectionRule(when blocked: Bool, event: ConnectionEvent) -> NetworkRule? {
        guard blocked else { return nil }
        return NetworkRule(
            id: 0, name: "feed-cidr", kind: .connection, action: .silent_deny, priority: false, rank: RuleParse.feedRank,
            direction: .any, processCDHashes: [], processSigningIDs: [], processTeamIDs: [],
            remoteAddresses: [], remoteHostnames: [], remoteDomains: [], ports: [], protocols: [],
            dnsResponse: .nxdomain, source: RuleParse.feedSource)
    }

    private func implicitFeedDNSRule(label: String) -> NetworkRule {
        NetworkRule(
            id: 0, name: label, kind: .dns, action: .silent_deny, priority: false, rank: RuleParse.feedRank,
            direction: .any, processCDHashes: [], processSigningIDs: [], processTeamIDs: [],
            remoteAddresses: [], remoteHostnames: [], remoteDomains: [], ports: [], protocols: [],
            dnsResponse: .nxdomain, source: RuleParse.feedSource)
    }

    private func matchesConnection(_ rule: NetworkRule, _ event: ConnectionEvent) -> Bool {
        guard rule.kind == .connection else { return false }
        guard directionMatches(rule.direction, event.direction) else { return false }
        guard processMatches(rule, signingID: event.signingID, teamID: event.teamID, cdHash: event.cdHash) else {
            return false
        }
        guard transportMatches(rule, port: event.port, proto: event.protocolNumber) else { return false }
        return remoteMatches(rule, ipv4: event.remoteIPv4, hostname: event.remoteHostname)
    }

    private func matchesDNS(_ rule: NetworkRule, _ qname: String) -> Bool {
        guard rule.kind == .dns else { return false }
        for host in rule.remoteHostnames where host == qname { return true }
        for domain in rule.remoteDomains where nameMatchesDomain(qname, domain: domain) { return true }
        return false
    }

    private func directionMatches(_ rule: NetworkRule.Direction, _ flow: SocketFilter.Direction) -> Bool {
        switch rule {
        case .any: return true
        case .outgoing: return flow == .outbound
        case .incoming: return flow == .inbound
        }
    }

    private func processMatches(_ rule: NetworkRule, signingID: String?, teamID: String?, cdHash: String?) -> Bool {
        let needsProcess = !rule.processCDHashes.isEmpty || !rule.processSigningIDs.isEmpty || !rule.processTeamIDs.isEmpty
        guard needsProcess else { return true }
        if let cdHash, rule.processCDHashes.contains(cdHash.lowercased()) { return true }
        if let signingID, rule.processSigningIDs.contains(where: { $0.caseInsensitiveCompare(signingID) == .orderedSame }) {
            return true
        }
        if let teamID, rule.processTeamIDs.contains(teamID.uppercased()) { return true }
        if let signingID, let team = signingID.split(separator: ":", maxSplits: 1).first,
           rule.processTeamIDs.contains(String(team).uppercased()) {
            return true
        }
        return false
    }

    private func transportMatches(_ rule: NetworkRule, port: UInt16, proto: UInt8) -> Bool {
        if !rule.protocols.isEmpty, !rule.protocols.contains(proto) { return false }
        if rule.ports.isEmpty { return true }
        return rule.ports.contains { port >= $0.low && port <= $0.high }
    }

    private func remoteMatches(_ rule: NetworkRule, ipv4: UInt32?, hostname: String?) -> Bool {
        let hasRemote = !rule.remoteAddresses.isEmpty || !rule.remoteHostnames.isEmpty || !rule.remoteDomains.isEmpty
        guard hasRemote else { return true }
        if let ipv4 {
            for cidr in rule.remoteAddresses {
                switch cidr {
                case .v4(let net, let prefix):
                    if AddressRanges<UInt32>.range(network: net, prefix: prefix).0 <= ipv4,
                       ipv4 <= AddressRanges<UInt32>.range(network: net, prefix: prefix).1 { return true }
                case .v6: break
                }
            }
        }
        if let hostname {
            if rule.remoteHostnames.contains(hostname) { return true }
            for domain in rule.remoteDomains where nameMatchesDomain(hostname, domain: domain) { return true }
        }
        return false
    }

    private func nameMatchesDomain(_ name: String, domain: String) -> Bool {
        if name == domain { return true }
        return name.hasSuffix("." + domain)
    }

    // MARK: - Precedence (Workshop subset)

    private func precedence(_ a: NetworkRule, _ b: NetworkRule, event: ConnectionEvent) -> Bool {
        if rankTier(a) != rankTier(b) { return rankTier(a) < rankTier(b) }
        let psA = processSpecificity(a, event: event)
        let psB = processSpecificity(b, event: event)
        if psA != psB { return psA < psB }
        let rtA = remoteTier(a, event: event)
        let rtB = remoteTier(b, event: event)
        if rtA != rtB { return rtA < rtB }
        if actionRank(a.action) != actionRank(b.action) { return actionRank(a.action) < actionRank(b.action) }
        return a.id < b.id
    }

    private func precedenceDNS(_ a: NetworkRule, _ b: NetworkRule, qname: String) -> Bool {
        if rankTier(a) != rankTier(b) { return rankTier(a) < rankTier(b) }
        let ha = hostnameDepth(a, qname: qname)
        let hb = hostnameDepth(b, qname: qname)
        if ha != hb { return ha < hb }
        if actionRank(a.action) != actionRank(b.action) { return actionRank(a.action) < actionRank(b.action) }
        return a.id < b.id
    }

    private func rankTier(_ rule: NetworkRule) -> Int {
        rule.priority ? Int.max : rule.rank
    }

    private enum ProcessTier: Int {
        case cdhash = 4, signing = 3, team = 2, any = 1
    }

    private func processSpecificity(_ rule: NetworkRule, event: ConnectionEvent) -> Int {
        if let cd = event.cdHash, rule.processCDHashes.contains(cd.lowercased()) { return ProcessTier.cdhash.rawValue }
        if let sid = event.signingID,
           rule.processSigningIDs.contains(where: { $0.caseInsensitiveCompare(sid) == .orderedSame }) {
            return ProcessTier.signing.rawValue
        }
        if let team = event.teamID, rule.processTeamIDs.contains(team.uppercased()) { return ProcessTier.team.rawValue }
        if rule.processCDHashes.isEmpty, rule.processSigningIDs.isEmpty, rule.processTeamIDs.isEmpty {
            return ProcessTier.any.rawValue
        }
        return ProcessTier.any.rawValue
    }

    private enum RemoteTier: Int {
        case ip = 5, cidr = 4, hostname = 3, domain = 2, any = 1
    }

    private func remoteTier(_ rule: NetworkRule, event: ConnectionEvent) -> Int {
        if let ipv4 = event.remoteIPv4, rule.remoteAddresses.contains(where: { containsIPv4($0, ipv4) }) {
            if rule.remoteAddresses.contains(where: { if case .v4(let n, let p) = $0, p == 32, n == ipv4 { return true }; return false }) {
                return RemoteTier.ip.rawValue
            }
            return RemoteTier.cidr.rawValue
        }
        if let host = event.remoteHostname, rule.remoteHostnames.contains(host) { return RemoteTier.hostname.rawValue }
        if let host = event.remoteHostname, rule.remoteDomains.contains(where: { nameMatchesDomain(host, domain: $0) }) {
            return RemoteTier.domain.rawValue
        }
        if rule.remoteAddresses.isEmpty, rule.remoteHostnames.isEmpty, rule.remoteDomains.isEmpty { return RemoteTier.any.rawValue }
        return RemoteTier.any.rawValue
    }

    private func containsIPv4(_ cidr: CIDRRule, _ ipv4: UInt32) -> Bool {
        guard case .v4(let net, let prefix) = cidr else { return false }
        let r = AddressRanges<UInt32>.range(network: net, prefix: prefix)
        return r.0 <= ipv4 && ipv4 <= r.1
    }

    private func hostnameDepth(_ rule: NetworkRule, qname: String) -> Int {
        if rule.remoteHostnames.contains(qname) { return 100 + qname.split(separator: ".").count }
        for domain in rule.remoteDomains where nameMatchesDomain(qname, domain: domain) {
            return qname.split(separator: ".").count
        }
        return 0
    }

    private func actionRank(_ action: NetworkRule.Action) -> Int {
        switch action {
        case .deny: return 4
        case .silent_deny: return 3
        case .allow: return 2
        case .audit: return 1
        }
    }
}

extension CIDRRule {
    public static func parse(_ text: String) -> CIDRRule? {
        ListParser.parseCIDR(Substring(text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}