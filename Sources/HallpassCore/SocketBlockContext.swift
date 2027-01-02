/// Which policy matched a socket block, for local alerts and logs.
public struct SocketBlockContext: Sendable, Equatable {
    public var ruleName: String?
    public var ruleSource: String?

    public init(ruleName: String? = nil, ruleSource: String? = nil) {
        self.ruleName = ruleName
        self.ruleSource = ruleSource
    }

    public static let feed = SocketBlockContext(ruleName: "feed-cidr", ruleSource: RuleParse.feedSource)
}