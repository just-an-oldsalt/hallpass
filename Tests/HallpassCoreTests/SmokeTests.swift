import Testing
@testable import HallpassCore

@Test func identityDerivesEveryName() {
    let id = Identity(teamID: "ABCDE12345", appID: "com.example.hallpass")
    #expect(id.agentAppID == "com.example.hallpass.agent")
    #expect(id.extensionID == "com.example.hallpass.netd")
    #expect(id.appGroup == "ABCDE12345.com.example.hallpass")
    #expect(id.machServiceName == "ABCDE12345.com.example.hallpass.netd")
    #expect(id.logSubsystem == "com.example.hallpass")
    #expect(id.appRequirement.hasSuffix(#"leaf[subject.OU] = "ABCDE12345" and identifier "com.example.hallpass""#))
    #expect(id.extensionRequirement.contains(#"identifier "com.example.hallpass.netd""#))
    #expect(id.appRequirement.contains("1.2.840.113635.100.6.1.13")) // Developer ID only
}
