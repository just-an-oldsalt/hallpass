import CryptoKit
import Foundation
import HallpassCore

/// Keeps `RuleSetStore` current from `RulesURL` or a root-owned local JSON file.
actor RulesLoader {
    let policy: ProviderPolicy
    let store: RuleSetStore
    private let fetcher: ListFetcher
    private var currentSHA256: [UInt8]?
    private var failures = 0
    private var loop: Task<Void, Never>?
    private var refreshing = false
    private var stopped = false
    private var started = false
    private var state: FetchState
    private var rulesSummary: ExtensionStatus.RulesSummary?
    private var lastAttempt: ExtensionStatus.Attempt?
    private var nextRefreshAt: Date?
    private var ignoredKeys: [String] = []

    init?(policy: ProviderPolicy, store: RuleSetStore) {
        guard policy.rulesURL != nil else { return nil }
        self.policy = policy
        self.store = store
        guard let feed = policy.rulesFeedPolicy else { return nil }
        self.fetcher = ListFetcher(policy: feed)
        self.state = RulesLoader.loadFetchState()
    }

    func start() {
        if let cached = Self.loadCache() {
            install(cached.document, sha256: cached.sha256, from: "cache", at: state.listInstalledAt)
        }
        started = true
        loop = Task { await run() }
    }

    func stop() {
        stopped = true
        loop?.cancel()
    }

    private func run() async {
        while !Task.isCancelled, !stopped {
            let delay = await cycle()
            try? await Task.sleep(for: delay)
        }
    }

    private func cycle() async -> Duration {
        refreshing = true
        let ok = await refresh()
        refreshing = false
        failures = ok ? 0 : failures + 1
        if ok { state.lastSuccessAt = Date(); Self.saveFetchState(state) }
        let refresh = policy.rulesRefreshInterval
        let delay = ok ? refresh : jittered(retryDelay(afterFailures: failures, refresh: refresh))
        nextRefreshAt = Date().addingTimeInterval(TimeInterval(delay.components.seconds))
        return delay
    }

    @discardableResult
    func refreshNow() async -> Bool {
        guard started, !refreshing, !stopped else { return false }
        loop?.cancel()
        let delay = await cycle()
        guard !stopped else { return true }
        loop = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await run()
        }
        return true
    }

    func status() -> (
        rules: ExtensionStatus.RulesSummary?, attempt: ExtensionStatus.Attempt?, lastSuccessAt: Date?,
        nextRefreshAt: Date?, failures: Int, ignored: [String]
    ) {
        (rulesSummary, lastAttempt, state.lastSuccessAt, nextRefreshAt, failures, ignoredKeys)
    }

    private func refresh() async -> Bool {
        guard let url = policy.rulesURL else { return loadFile() }
        if await fetch(url) { return true }
        if currentSHA256 == nil { _ = loadFile() }
        return false
    }

    private func fetch(_ url: URL) async -> Bool {
        guard let feed = policy.rulesFeedPolicy else { return false }
        state.retarget(url.absoluteString)
        do {
            var expected: String?
            if let hashURL = feed.listSHA256URL {
                let hash = try await fetcher.fetch(hashURL, state: nil)
                guard hash.status == 200 else {
                    record(hashURL.absoluteString, .failed, "SHA-256 file: HTTP status \(hash.status)")
                    return false
                }
                let text = String(decoding: hash.body, as: UTF8.self)
                if let expectedBytes = ListUpdate.parseHash(text), expectedBytes == currentSHA256 {
                    record(url.absoluteString, .unchanged)
                    return true
                }
                expected = text
            }
            let response = try await fetcher.fetch(url, state: nil)
            return apply(
                RulesUpdate.evaluate(
                    status: response.status, body: response.body, expectedSHA256: expected,
                    currentSHA256: currentSHA256, maxBytes: policy.maxRulesBytes),
                source: url.absoluteString, body: response.body)
        } catch {
            let text = (error as? URLError).map { "\($0.localizedDescription) (URLError \($0.code.rawValue))" }
                ?? String(describing: error)
            Log.list.error("rules download failed: \(text, privacy: .public)")
            record(url.absoluteString, .failed, text)
            return false
        }
    }

    private func loadFile() -> Bool {
        let path = policy.rulesPath
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            let owner = (attributes[.ownerAccountID] as? NSNumber)?.intValue ?? -1
            let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o777
            guard owner == 0, mode & 0o022 == 0 else {
                record(path, .failed, "not owned by root, or writable by others")
                return false
            }
            let body = try Data(contentsOf: URL(fileURLWithPath: path))
            return apply(
                RulesUpdate.evaluate(
                    status: 200, body: body, expectedSHA256: nil, currentSHA256: currentSHA256,
                    maxBytes: policy.maxRulesBytes),
                source: path, body: body)
        } catch {
            return false
        }
    }

    private func apply(_ outcome: RulesUpdate.Outcome, source rawSource: String, body: Data?) -> Bool {
        guard !stopped else { return false }
        let source = ExtensionStatus.redact(rawSource)
        switch outcome {
        case .unchanged:
            record(source, .unchanged)
            return true
        case .accept(let document, let sha256):
            install(document, sha256: sha256, from: source, at: Date())
            if let body, !stopped { _ = Self.writeCache(body) }
            state.listInstalledAt = Date()
            Self.saveFetchState(state)
            record(source, .accepted)
            return true
        case .reject(let reason):
            record(source, .rejected, reason.description)
            Log.list.error("rejected rules \(source, privacy: .public): \(reason.description, privacy: .public)")
            return false
        }
    }

    private func install(_ document: RuleDocument, sha256: [UInt8], from source: String, at installedAt: Date?) {
        currentSHA256 = sha256
        ignoredKeys = document.ignored
        store.replaceCustom(document)
        rulesSummary = ExtensionStatus.RulesSummary(
            source: source, loadedAt: installedAt ?? Date(), ruleCount: document.rules.count,
            sha256Prefix: sha256.prefix(8).map { String(format: "%02x", $0) }.joined(),
            ignoredCount: document.ignored.count)
        Log.list.notice(
            "rules loaded from \(source, privacy: .public): \(document.rules.count) rules, \(document.ignored.count) ignored field(s)")
    }

    private func record(_ source: String, _ result: ExtensionStatus.Attempt.Result, _ detail: String? = nil) {
        lastAttempt = .init(at: Date(), source: ExtensionStatus.redact(source), result: result, detail: detail)
    }

    private static let cacheName = "rules.cache"
    private static let stateName = "rules-fetch-state.json"

    private static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Hallpass.appGroup)
    }

    private static func loadCache() -> (document: RuleDocument, sha256: [UInt8])? {
        guard let url = container?.appendingPathComponent(cacheName),
              let data = try? Data(contentsOf: url)
        else { return nil }
        let doc = RuleParse.parse(data)
        let sha = Array(SHA256.hash(data: data))
        return (doc, sha)
    }

    @discardableResult
    private static func writeCache(_ body: Data) -> Bool {
        guard let url = container?.appendingPathComponent(cacheName) else { return false }
        do {
            try body.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func loadFetchState() -> FetchState {
        guard let url = container?.appendingPathComponent(stateName),
              let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(FetchState.self, from: data)
        else { return FetchState() }
        return state
    }

    static func saveFetchState(_ state: FetchState) {
        guard let url = container?.appendingPathComponent(stateName),
              let data = try? JSONEncoder().encode(state)
        else { return }
        try? data.write(to: url, options: .atomic)
    }
}