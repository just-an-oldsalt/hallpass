import Synchronization

/// Outbound TCP/UDP verdicts against listed IPv4 ranges.
///
/// Domain rules do not apply: a line that names a host blocks DNS only.
/// IPv6 is not enforced. An empty list, an unreadable endpoint, or anything
/// that is not outbound TCP or UDP is allowed (fail-open), matching the DNS
/// proxy. `MonitorOnly` counts and reports a match without dropping it.
public final class SocketFilter: Sendable {
    public let store: BlocklistStore
    public let counters = FilterCounters()
    private let monitorOnly = Atomic<Bool>(false)

    public init(store: BlocklistStore) {
        self.store = store
    }

    /// Sets monitor mode at each filter start. A match then comes back as
    /// `.wouldDrop` and the flow is allowed.
    public func configure(monitorOnly: Bool) {
        self.monitorOnly.store(monitorOnly, ordering: .relaxed)
    }

    public var isMonitorOnly: Bool { monitorOnly.load(ordering: .relaxed) }

    public enum Transport: Sendable, Equatable {
        case tcp, udp, other
    }

    public enum Direction: Sendable, Equatable {
        case outbound, inbound
    }

    public enum Verdict: Sendable, Equatable {
        case allow
        case drop(IPAddress, SocketBlockContext?)
        /// Monitor mode: the flow is allowed, and would have been dropped.
        case wouldDrop(IPAddress, SocketBlockContext?)
    }

    /// `address` is nil for a hostname, an IPv6 endpoint, or a flow whose
    /// remote end could not be read. Those pass.
    public func decide(
        address: IPAddress?, transport: Transport, direction: Direction, port: UInt16 = 0,
        signingID: String? = nil, rules: RuleEvaluator? = nil
    ) -> Verdict {
        guard direction == .outbound, transport == .tcp || transport == .udp else { return .allow }
        counters.socketFlows.add(1, ordering: .relaxed)
        guard let address, case .v4(let ipv4) = address else {
            SocketMetrics.record(verdict: .allow)
            return .allow
        }
        let feedBlock = store.current.isBlocked(address)
        if let rules {
            let proto: UInt8 = transport == .tcp ? 6 : 17
            let event = ConnectionEvent(
                remoteIPv4: ipv4, port: port, protocolNumber: proto, direction: direction,
                signingID: signingID, feedBlocksIPv4: feedBlock)
            if let verdict = rules.connection(event, monitorOnly: isMonitorOnly) {
                return applyRuleVerdict(verdict, address: address)
            }
        }
        guard feedBlock else {
            SocketMetrics.record(verdict: .allow)
            return .allow
        }
        return applyFeedBlock(address: address)
    }

    private func applyRuleVerdict(_ rule: RuleVerdict, address: IPAddress) -> Verdict {
        switch rule.action {
        case .allow, .audit:
            SocketMetrics.record(verdict: .allow)
            return .allow
        case .deny, .silent_deny:
            let context = SocketBlockContext(ruleName: rule.ruleName, ruleSource: rule.ruleSource)
            if rule.wouldEnforce, isMonitorOnly {
                counters.socketWouldBlock.add(1, ordering: .relaxed)
                let v: Verdict = .wouldDrop(address, context)
                SocketMetrics.record(verdict: v)
                return v
            }
            if rule.wouldEnforce {
                counters.socketBlocked.add(1, ordering: .relaxed)
                let v: Verdict = .drop(address, context)
                SocketMetrics.record(verdict: v)
                return v
            }
            SocketMetrics.record(verdict: .allow)
            return .allow
        }
    }

    private func applyFeedBlock(address: IPAddress) -> Verdict {
        let verdict: Verdict
        if isMonitorOnly {
            counters.socketWouldBlock.add(1, ordering: .relaxed)
            verdict = .wouldDrop(address, .feed)
        } else {
            counters.socketBlocked.add(1, ordering: .relaxed)
            verdict = .drop(address, .feed)
        }
        SocketMetrics.record(verdict: verdict)
        return verdict
    }
}
