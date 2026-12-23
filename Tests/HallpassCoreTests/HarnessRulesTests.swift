import Foundation
import Testing
@testable import HallpassCore

@Test func harnessRulesJSONParses() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let url = root.appending(path: "tools/harness/cookbook-dev-rules.json")
    let data = try Data(contentsOf: url)
    let doc = RuleParse.parse(data)
    #expect(doc.rules.count == 8)
    #expect(doc.ignored.isEmpty)
}

@Test func harnessRuleOnlyCIDRBlocksInEvaluator() {
    let deny = NetworkRule(
        id: 1, name: "harness-connection-silent-deny-testnet-2", kind: .connection, action: .silent_deny,
        priority: false, rank: 40, direction: .outgoing, processCDHashes: [], processSigningIDs: [],
        processTeamIDs: [], remoteAddresses: [CIDRRule.parse("198.51.101.0/24")!], remoteHostnames: [],
        remoteDomains: [], ports: [], protocols: [6, 17], dnsResponse: .nxdomain, source: "harness")
    let evaluator = RuleEvaluator(connectionRules: [deny], dnsRules: [])
    let event = ConnectionEvent(
        remoteIPv4: 0xC6_33_65_01, port: 443, protocolNumber: 6, direction: .outbound,
        signingID: nil, feedBlocksIPv4: false)
    let verdict = evaluator.connection(event, monitorOnly: false)
    #expect(verdict?.action == .silent_deny)
}