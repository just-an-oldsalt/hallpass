import Foundation
import Testing
@testable import HallpassCore

@Test func feedCIDRBlockedUnlessSigningAllowWins() {
    let allow = NetworkRule(
        id: 2, name: "allow-terminal", kind: .connection, action: .allow, priority: false, rank: 100,
        direction: .outgoing, processCDHashes: [], processSigningIDs: ["ABCDE12345:com.apple.Terminal"],
        processTeamIDs: [], remoteAddresses: [CIDRRule.parse("198.51.100.0/24")!], remoteHostnames: [],
        remoteDomains: [], ports: [], protocols: [], dnsResponse: .nxdomain, source: "mdm")
    let evaluator = RuleEvaluator(connectionRules: [allow], dnsRules: [])
    let event = ConnectionEvent(
        remoteIPv4: 0xC6_33_64_01, port: 443, protocolNumber: 6, direction: .outbound,
        signingID: "ABCDE12345:com.apple.Terminal", feedBlocksIPv4: true)
    let verdict = evaluator.connection(event, monitorOnly: false)
    #expect(verdict?.action == .allow)

    let other = ConnectionEvent(
        remoteIPv4: 0xC6_33_64_01, port: 443, protocolNumber: 6, direction: .outbound,
        signingID: "ABCDE12345:com.other.app", feedBlocksIPv4: true)
    let block = evaluator.connection(other, monitorOnly: false)
    #expect(block?.action == .silent_deny)
}

@Test func dnsAllowHostnameBeatsFeedDeny() {
    let denyZone = NetworkRule(
        id: 1, name: "deny-zone", kind: .dns, action: .silent_deny, priority: false, rank: 50,
        direction: .any, processCDHashes: [], processSigningIDs: [], processTeamIDs: [],
        remoteAddresses: [], remoteHostnames: [], remoteDomains: ["rules-test.oldsalt.zone"],
        ports: [], protocols: [], dnsResponse: .nxdomain, source: "mdm")
    let allowAPI = NetworkRule(
        id: 2, name: "allow-api", kind: .dns, action: .allow, priority: false, rank: 200,
        direction: .any, processCDHashes: [], processSigningIDs: [], processTeamIDs: [],
        remoteAddresses: [], remoteHostnames: ["api.rules-test.oldsalt.zone"], remoteDomains: [],
        ports: [], protocols: [], dnsResponse: .nxdomain, source: "mdm")
    let evaluator = RuleEvaluator(connectionRules: [], dnsRules: [denyZone, allowAPI])
    let api = evaluator.dns(
        DNSEvent(qname: "api.rules-test.oldsalt.zone", feedWouldBlock: true, feedRuleLabel: "evil.com"),
        monitorOnly: false)
    #expect(api?.action == .allow)
    let sub = evaluator.dns(
        DNSEvent(qname: "other.rules-test.oldsalt.zone", feedWouldBlock: true), monitorOnly: false)
    #expect(sub?.action == .silent_deny)
}

@Test func monitorNeverEnforcesDeny() {
    let deny = NetworkRule(
        id: 1, name: "deny-all-testnet", kind: .connection, action: .deny, priority: false, rank: 10,
        direction: .outgoing, processCDHashes: [], processSigningIDs: [], processTeamIDs: [],
        remoteAddresses: [CIDRRule.parse("198.51.100.0/24")!], remoteHostnames: [], remoteDomains: [],
        ports: [], protocols: [], dnsResponse: .nxdomain, source: "mdm")
    let evaluator = RuleEvaluator(connectionRules: [deny], dnsRules: [])
    let event = ConnectionEvent(
        remoteIPv4: 0xC6_33_64_01, port: 443, protocolNumber: 6, direction: .outbound,
        signingID: nil, feedBlocksIPv4: false)
    let verdict = evaluator.connection(event, monitorOnly: true)
    #expect(verdict?.action == .audit)
    #expect(verdict?.wouldEnforce == true)
}

@Test func rulesJSONParsesCookbookFixture() throws {
    let url = URL(fileURLWithPath: "tools/fixtures/cookbook-rules.json", relativeTo: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
    let data = try Data(contentsOf: url)
    let doc = RuleParse.parse(data)
    #expect(doc.rules.count == 4)
}