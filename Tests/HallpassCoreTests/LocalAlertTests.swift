import Foundation
import Testing
@testable import HallpassCore

@Test func localAlertsIncreaseSequence() {
    let feed = LocalAlertFeed(capacity: 5)
    let a = feed.record(kind: .dnsBlocked, title: "t", subtitle: "s")
    let b = feed.record(kind: .socketBlocked, title: "t2", subtitle: "s2")
    #expect(b == a + 1)
    let batch = feed.since(0)
    #expect(batch.alerts.count == 2)
    #expect(batch.latestSequence == b)
    #expect(feed.since(b).alerts.isEmpty)
}

@Test func agentIdentityStripsSuffix() {
    let id = Identity(teamID: "TEAM", appID: "com.example.hallpass")
    #expect(id.agentAppID == "com.example.hallpass.agent")
    #expect(id.clientAppRequirement.contains("com.example.hallpass.agent"))
}