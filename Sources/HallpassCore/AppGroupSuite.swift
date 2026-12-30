import Foundation

/// Shared `UserDefaults` suite for the Hallpass app group (app, agent, extension).
enum AppGroupSuite {
    static func defaults() -> UserDefaults? {
        let team = Identity.runningTeamID() ?? "UNSIGNED"
        let appID = runningAppID()
        return UserDefaults(suiteName: Identity(teamID: team, appID: appID).appGroup)
    }

    private static func runningAppID() -> String {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.oldsalt.hallpass"
        if bundleID.hasSuffix(".netd") { return String(bundleID.dropLast(".netd".count)) }
        if bundleID.hasSuffix(".agent") { return String(bundleID.dropLast(".agent".count)) }
        return bundleID
    }
}