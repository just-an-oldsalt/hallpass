import Darwin
import Foundation
import Network
@preconcurrency import NetworkExtension
import HallpassCore
import Synchronization

/// Socket-level enforcement for listed IPv4 ranges. Uses the same list
/// pipeline as the DNS proxy (`ProviderPolicy` + `ListLoader`).
final class FilterDataProvider: NEFilterDataProvider, @unchecked Sendable {
    private let ruleStore = RuleSetStore()
    private let socket = SocketFilter(store: BlocklistStore())
    private let loader = Mutex<ListLoader?>(nil)
    private let rulesLoader = Mutex<RulesLoader?>(nil)

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        Log.provider.notice("startFilter")
        let vendor = filterConfiguration.vendorConfiguration as? [String: Any] ?? [:]
        let policy = ProviderPolicy(vendor)
        for problem in policy.ignored {
            Log.provider.error("filter policy value ignored: \(Log.clean(problem), privacy: .public)")
        }
        socket.store.replace(policy.blocklist(.empty))
        socket.configure(monitorOnly: policy.monitorOnly)
        guard let listLoader = ListLoader(policy: policy, store: socket.store) else {
            return completionHandler(nil)
        }
        loader.withLock { $0 = listLoader }
        let rulesLoader = RulesLoader(policy: policy, store: ruleStore)
        self.rulesLoader.withLock { $0 = rulesLoader }
        ExtensionHooks.socketCounters.withLock { $0 = socket.counters }
        ExtensionHooks.refreshSockets.withLock { $0 = {
            let list = await listLoader.refreshNow()
            let rules = await rulesLoader?.refreshNow() ?? false
            return list || rules
        } }
        Task { await listLoader.start() }
        if let rulesLoader { Task { await rulesLoader.start() } }
        if policy.monitorOnly { Log.provider.notice("MonitorOnly: socket filter drops nothing") }
        completionHandler(nil)
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        Log.provider.notice("stopFilter reason=\(reason.rawValue, privacy: .public)")
        if let listLoader = loader.withLock({ $0 }) { Task { await listLoader.stop() } }
        if let rulesLoader = rulesLoader.withLock({ $0 }) { Task { await rulesLoader.stop() } }
        ExtensionHooks.socketCounters.withLock { $0 = nil }
        ExtensionHooks.refreshSockets.withLock { $0 = nil }
        completionHandler()
    }

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        let signingID = Self.signingID(flow)
        let verdict = socket.decide(
            address: Self.remoteIPv4(flow),
            transport: Self.transport(flow),
            direction: Self.direction(flow),
            port: Self.remotePort(flow),
            signingID: signingID,
            rules: ruleStore.evaluator)
        switch verdict {
        case .allow:
            return .allow()
        case .drop(let ip, let ctx), .wouldDrop(let ip, let ctx):
            let ipText = Self.log(ip)
            Log.provider.notice("\(verdict.logLabel, privacy: .public) \(ipText, privacy: .public)")
            Log.socketBlocked(
                ip: ipText, app: signingID, monitoring: socket.isMonitorOnly,
                ruleName: ctx?.ruleName, ruleSource: ctx?.ruleSource)
            if socket.isMonitorOnly {
                return .allow()
            }
            return .drop()
        }
    }

    private static func log(_ ip: HallpassCore.IPAddress) -> String {
        switch ip {
        case .v4(let n):
            let o1 = UInt8((n >> 24) & 0xff), o2 = UInt8((n >> 16) & 0xff)
            let o3 = UInt8((n >> 8) & 0xff), o4 = UInt8(n & 0xff)
            return "\(o1).\(o2).\(o3).\(o4)"
        case .v6: return "ipv6"
        }
    }

    private static func direction(_ flow: NEFilterFlow) -> SocketFilter.Direction {
        switch flow.direction {
        case .outbound: return .outbound
        default: return .inbound
        }
    }

    private static func transport(_ flow: NEFilterFlow) -> SocketFilter.Transport {
        guard let socketFlow = flow as? NEFilterSocketFlow else { return .other }
        switch socketFlow.socketProtocol {
        case IPPROTO_TCP: return .tcp
        case IPPROTO_UDP: return .udp
        default: return .other
        }
    }

    private static func remoteIPv4(_ flow: NEFilterFlow) -> HallpassCore.IPAddress? {
        guard let socketFlow = flow as? NEFilterSocketFlow, let endpoint = socketFlow.remoteFlowEndpoint else {
            return nil
        }
        guard case .hostPort(let host, _) = endpoint else { return nil }
        guard case .ipv4(let ipv4) = host else { return nil }
        var value: UInt32 = 0
        for b in ipv4.rawValue { value = (value << 8) | UInt32(b) }
        return .v4(value)
    }

    private static func remotePort(_ flow: NEFilterFlow) -> UInt16 {
        guard let socketFlow = flow as? NEFilterSocketFlow,
              let endpoint = socketFlow.remoteFlowEndpoint,
              case .hostPort(_, let port) = endpoint
        else { return 0 }
        return UInt16(truncatingIfNeeded: port.rawValue)
    }

    private static func signingID(_ flow: NEFilterFlow) -> String? {
        FilterFlowIdentity.signingIdentifier(flow: flow)
    }
}

private extension SocketFilter.Verdict {
    var logLabel: String {
        switch self {
        case .allow: return "socket allow"
        case .drop: return "socket drop"
        case .wouldDrop: return "socket would drop"
        }
    }
}