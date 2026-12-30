import Foundation
import HallpassCore
import Synchronization

/// Entry point. The command-line modes run and exit before any window or
/// app object exists, so a Jamf extension attribute (running as root, with
/// no user session) can call the app binary directly:
///
///     /Applications/Hallpass.app/Contents/MacOS/Hallpass --jamf
///
/// --status    the extension's status as JSON
/// --jamf      one line for a Jamf extension attribute: <result>OK: ...</result>
/// --refresh   download or read the list now, then print the status as JSON
/// --activate  submit the system extension and wait for the answer, for a
///             package post-install script
/// --enable-cookbook
///             write the DNS proxy and filter configuration and turn them on
/// --enable-local-monitor
///             turn on with /Library/Application Support/Hallpass/blocklist.txt
///             and MonitorOnly (needs `make install-test-list`)
/// --enable-local
///             same list, enforcement on (blocks example.com and 198.51.100.1)
/// --enable-dev-harness
///             enforce mode with cookbook-dev list + rules (see tools/harness)
@main
enum Main {
    static func main() {
        let args = Set(CommandLine.arguments.dropFirst())
        if args.contains("--jamf") {
            exit(CommandLineTool.jamf())
        } else if args.contains("--status") {
            exit(CommandLineTool.status(refresh: false))
        } else if args.contains("--refresh") {
            exit(CommandLineTool.status(refresh: true))
        } else if args.contains("--activate") {
            exit(CommandLineTool.activate())
        } else if args.contains("--enable-cookbook") {
            exit(CommandLineTool.enable(UserSettings()))
        } else if args.contains("--enable-local-monitor") {
            exit(CommandLineTool.enable(.localMonitorTest))
        } else if args.contains("--enable-local") {
            var local = UserSettings.localMonitorTest
            local.monitorOnly = false
            exit(CommandLineTool.enable(local))
        } else if args.contains("--enable-dev-harness") {
            let base = ProcessInfo.processInfo.environment["COOKBOOK_DEV"] ?? "https://cookbook-dev.oldsalt.zone"
            exit(CommandLineTool.enableHarness(base: base))
        }
        #if HALLPASS_DEV_CONTROLS
        consumeTestPolicyArgument()
        #endif
        HallpassApp.main()
    }

    #if HALLPASS_DEV_CONTROLS
    /// `-TestPolicy` followed by an XML property list or `{}` for defaults.
    private static func consumeTestPolicyArgument() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let index = args.firstIndex(of: "-TestPolicy"), index + 1 < args.count else { return }
        let raw = args[index + 1]
        if raw == "{}" {
            UserDefaults.standard.set([String: Any](), forKey: "TestPolicy")
            return
        }
        guard let data = raw.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let policy = plist as? [String: Any]
        else { return }
        UserDefaults.standard.set(policy, forKey: "TestPolicy")
    }
    #endif
}

enum CommandLineTool {
    static func status(refresh: Bool) -> Int32 {
        switch fetch(refresh: refresh) {
        case .success(let status?):
            print(String(decoding: (try? ExtensionStatus.encoder.encode(status)) ?? Data(), as: UTF8.self))
            return 0
        case .success(nil):
            printError(ControlChannel.proxyNotStarted)
            return 2
        case .failure(let error):
            printError("cannot reach the Hallpass extension: \(error.localizedDescription). If the extension is restarting, try again in a minute.")
            return 1
        }
    }

    /// Always exits 0: Jamf records the printed line, not the exit code.
    static func jamf() -> Int32 {
        let line: String
        switch fetch(refresh: false) {
        case .success(let status?): line = status.healthLine()
        case .success(nil): line = "NOT RUNNING: the proxy is not started (check ProviderDesignatedRequirement)"
        case .failure: line = "NOT RUNNING: the extension does not answer"
        }
        print("<result>\(line)</result>")
        return 0
    }

    /// Exit 0 when activated (now or after reboot), 3 when waiting for user
    /// approval (the MDM profile is missing), 1 on failure.
    static func activate() -> Int32 {
        let activator = CommandLineActivator()
        activator.submit()
        // OSSystemExtensionManager answers on the main queue.
        while activator.result == nil {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        print("hallpass: \(activator.message)")
        return activator.result ?? 1
    }

    static func enableHarness(base: String) -> Int32 {
        enable(configuration: UserSettings.cookbookDevHarnessConfiguration(base: base))
    }

    /// Exit 0 when the proxy and filter are enabled, 1 on failure.
    static func enable(_ settings: UserSettings) -> Int32 {
        for problem in settings.problems {
            printError(problem)
            return 1
        }
        if settings.source == .localFile {
            let path = settings.listPath
            guard FileManager.default.isReadableFile(atPath: path) else {
                printError("missing or unreadable list at \(path); run make install-test-list")
                return 1
            }
        }
        return awaitEnable { $0.start(settings) }
    }

    static func enable(configuration: [String: Any]) -> Int32 {
        let policy = ProviderPolicy(configuration)
        guard policy.ignored.isEmpty else {
            printError(policy.ignored.joined(separator: "; "))
            return 1
        }
        return awaitEnable { $0.startHarness(configuration) }
    }

    private static func awaitEnable(_ run: (CommandLineEnabler) -> Void) -> Int32 {
        let runner = CommandLineEnabler()
        run(runner)
        let deadline = Date().addingTimeInterval(120)
        while !runner.finished, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        if let result = runner.code {
            print("hallpass: \(runner.text)")
            return result
        }
        printError("timed out enabling protection")
        return 1
    }

    /// While the extension restarts, the connection fails at once with
    /// "Couldn't communicate with a helper application". Try again for about
    /// five seconds before giving up. A timeout is not retried: it already
    /// took 15 seconds.
    private static func fetch(refresh: Bool) -> ControlClient.Outcome {
        var outcome = ControlClient.fetchBlocking(refresh: refresh)
        // After a system-extension swap, mach/XPC can lag; retry longer than a
        // normal status read.
        for _ in 0..<15 {
            guard case .failure(let error) = outcome, !(error is ControlClient.ClientError) else { break }
            Thread.sleep(forTimeInterval: 1)
            outcome = ControlClient.fetchBlocking(refresh: refresh)
        }
        return outcome
    }

    private static func printError(_ text: String) {
        FileHandle.standardError.write(Data("hallpass: \(text)\n".utf8))
    }
}

import SystemExtensions

private final class HarnessPolicyBox: @unchecked Sendable {
    let configuration: [String: Any]
    init(_ configuration: [String: Any]) { self.configuration = configuration }
}

/// Turns the DNS proxy and socket filter on with the same code path as the app.
final class CommandLineEnabler: @unchecked Sendable {
    private let outcome = Mutex<(code: Int32?, text: String)>((nil, ""))

    nonisolated var finished: Bool { outcome.withLock { $0.code != nil } }
    nonisolated var code: Int32? { outcome.withLock { $0.code } }
    nonisolated var text: String { outcome.withLock { $0.text } }

    nonisolated func start(_ settings: UserSettings) {
        Task { @MainActor in
            let proxy = ProxyConfigurator()
            let filter = FilterConfigurator()
            proxy.filter = filter
            if let error = await proxy.save(settings, enabled: true) {
                finish(1, "enable failed: \(error)")
            } else {
                finish(0, "protection enabled")
            }
        }
    }

    nonisolated func startHarness(_ configuration: [String: Any]) {
        let box = HarnessPolicyBox(configuration)
        Task { @MainActor in
            let proxy = ProxyConfigurator()
            let filter = FilterConfigurator()
            proxy.filter = filter
            if let error = await proxy.saveHarnessPolicy(box.configuration, enabled: true) {
                finish(1, "enable failed: \(error)")
            } else {
                finish(0, "protection enabled")
            }
        }
    }

    private nonisolated func finish(_ code: Int32, _ text: String) {
        outcome.withLock {
            guard $0.code == nil else { return }
            $0 = (code, text)
        }
    }
}

/// Headless activation for package post-install and `Hallpass --activate`.
final class CommandLineActivator: @unchecked Sendable {
    private(set) var result: Int32?
    private(set) var message = ""
    private let installer: SystemExtensionInstaller

    init() {
        let installer = SystemExtensionInstaller()
        installer.finishWhenNeedsApproval = true
        self.installer = installer
    }

    func submit() {
        installer.activate(onStatus: { _ in }) { [self] outcome in
            switch outcome {
            case .activated:
                finish(0, "extension activated")
            case .activatesAfterReboot:
                finish(0, "extension activates after a reboot")
            case .waitingForApproval:
                finish(3, "waiting for approval: install the MDM profile, or approve in System Settings")
            case .failed(let text):
                finish(1, "activation failed: \(text)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [self] in
            finish(1, "no answer from macOS within 120 seconds")
        }
    }

    private func finish(_ code: Int32, _ text: String) {
        guard result == nil else { return }
        message = text
        result = code
    }
}
