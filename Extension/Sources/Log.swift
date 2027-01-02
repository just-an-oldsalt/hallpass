import os
import HallpassCore

/// Unified-log categories. Block events are the SOC signal, so their fields are
/// `.public`: without that, the unified log redacts them as <private> and a
/// SIEM collecting the log sees nothing useful.
///
///     log stream --predicate 'subsystem == "<app bundle ID>"'
enum Log {
    static let provider = Logger(subsystem: Hallpass.logSubsystem, category: "provider")
    static let list = Logger(subsystem: Hallpass.logSubsystem, category: "list")
    static let flow = Logger(subsystem: Hallpass.logSubsystem, category: "flow")
    static let block = Logger(subsystem: Hallpass.logSubsystem, category: "block")
    static let event = Logger(subsystem: Hallpass.logSubsystem, category: "event")

    /// Text from the network or a list, made safe for a log line. A name
    /// with a newline in it could otherwise forge a second "blocked" line
    /// for a line-based SIEM. Bytes outside printable ASCII become \xNN.
    static func clean(_ text: String) -> String {
        var out = ""
        for byte in text.utf8.prefix(300) {
            if byte >= 0x20, byte < 0x7F, byte != UInt8(ascii: "\\") {
                out.unicodeScalars.append(Unicode.Scalar(byte))
            } else {
                out += String(format: "\\x%02x", byte)
            }
        }
        return out
    }

    static func blockedQuery(name: String, type: UInt16, rule: String, app: String, transport: String) {
        // The app ID too: an ad-hoc signed program chooses its own.
        let name = clean(name), rule = clean(rule), app = clean(app)
        block.notice(
            "blocked query name=\(name, privacy: .public) type=\(type, privacy: .public) rule=\(rule, privacy: .public) app=\(app, privacy: .public) via=\(transport, privacy: .public)")
        LocalAlertFeed.shared.record(
            kind: .dnsBlocked, title: "Blocked DNS lookup",
            subtitle: "\(displayApp(app)) tried \(name)", app: app, ruleName: rule)
    }

    /// `PermitOnly`. Its own verbs, so a SIEM rule that alerts on threat
    /// blocks does not fire for each name an admin has not permitted yet.
    static func denied(name: String, type: UInt16, monitoring: Bool, app: String, transport: String) {
        let verb = monitoring ? "would deny" : "denied query"
        let name = clean(name), app = clean(app)
        block.notice(
            "\(verb, privacy: .public) name=\(name, privacy: .public) type=\(type, privacy: .public) reason=notPermitted app=\(app, privacy: .public) via=\(transport, privacy: .public)")
        LocalAlertFeed.shared.record(
            kind: monitoring ? .deniedWould : .denied, title: monitoring ? "Would deny lookup" : "Denied lookup",
            subtitle: "\(displayApp(app)) tried \(name)", app: app)
    }

    /// Monitor mode. The verb differs from a block, so a SIEM rule that
    /// alerts on "blocked" does not fire for a lookup that went through.
    static func wouldBlock(name: String, reason: DNSFilter.Reason, app: String, transport: String) {
        response("would block", name: name, reason: reason, app: app, transport: transport)
    }

    static func blockedResponse(name: String, reason: DNSFilter.Reason, app: String, transport: String) {
        response("blocked answer", name: name, reason: reason, app: app, transport: transport)
    }

    private static func response(_ verb: String, name: String, reason: DNSFilter.Reason, app: String, transport: String) {
        let name = clean(name), app = clean(app)
        let detail: String
        let ruleName: String?
        switch reason {
        case .alias(let target, let rule):
            detail = "alias=\(clean(target)) rule=\(clean(rule))"
            ruleName = rule
        case .address(let address):
            detail = "address=\(address.description)"
            ruleName = "threat-list"
        }
        block.notice(
            "\(verb, privacy: .public) name=\(name, privacy: .public) \(detail, privacy: .public) app=\(app, privacy: .public) via=\(transport, privacy: .public)")
        let monitoring = verb.hasPrefix("would")
        LocalAlertFeed.shared.record(
            kind: monitoring ? .dnsWouldBlock : .dnsBlocked,
            title: monitoring ? "Would block DNS answer" : "Blocked DNS answer",
            subtitle: "\(displayApp(app)) — \(clean(name))", app: app, ruleName: ruleName)
    }

    static func socketBlocked(
        ip: String, app: String?, monitoring: Bool, ruleName: String? = nil, ruleSource: String? = nil
    ) {
        let appLabel = app.map { displayApp(clean($0)) } ?? "A process"
        LocalAlertFeed.shared.record(
            kind: monitoring ? .socketWouldBlock : .socketBlocked,
            title: monitoring ? "Would block connection" : "Blocked connection",
            subtitle: "\(appLabel) to \(ip)", app: app, ruleName: ruleName, ruleSource: ruleSource)
    }

    private static func displayApp(_ signingID: String) -> String {
        if let colon = signingID.lastIndex(of: ":") {
            return String(signingID[signingID.index(after: colon)...])
        }
        return signingID
    }
}
