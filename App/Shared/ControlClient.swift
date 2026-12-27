import Foundation
import HallpassCore
import Synchronization

/// Talks to the extension over XPC.
enum ControlClient {
    enum ClientError: LocalizedError {
        case timeout
        case badReply

        var errorDescription: String? {
            switch self {
            case .timeout: "no answer within the timeout"
            case .badReply: "the reply could not be read"
            }
        }
    }

    typealias Outcome = Result<ExtensionStatus?, Error>
    typealias AlertOutcome = Result<AlertBatch, Error>

    static func fetch(refresh: Bool, timeout: TimeInterval = 15, completion: @escaping @Sendable (Outcome) -> Void) {
        run(timeout: timeout, completion: completion) { control, reply in
            if refresh { control.refreshNow(reply: reply) } else { control.status(reply: reply) }
        } decode: { data in
            if data.isEmpty { return nil }
            return try ExtensionStatus.decoder.decode(ExtensionStatus.self, from: data)
        }
    }

    static func fetchAlerts(since sequence: UInt64, timeout: TimeInterval = 10,
                            completion: @escaping @Sendable (AlertOutcome) -> Void) {
        run(timeout: timeout, completion: completion) { control, reply in
            control.alertsSinceSequence(sequence, reply: reply)
        } decode: { data in
            try AlertBatch.decoder.decode(AlertBatch.self, from: data)
        }
    }

    /// One long-lived connection per process. Creating a new XPC session on
    /// every status poll left libxpc allocations behind; over days that grew to
    /// hundreds of MB in the GUI app.
    private final class ConnectionBox: @unchecked Sendable {
        nonisolated(unsafe) var connection: NSXPCConnection?
        let lock = Mutex(())
    }

    private static let shared = ConnectionBox()

    private static func makeConnection() -> NSXPCConnection {
        let connection = NSXPCConnection(
            machServiceName: ControlChannel.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HallpassControl.self)
        connection.setCodeSigningRequirement(ControlChannel.extensionRequirement)
        connection.resume()
        return connection
    }

    private static func borrowConnection() -> NSXPCConnection {
        shared.lock.withLock { _ in
            if let connection = shared.connection { return connection }
            let connection = makeConnection()
            shared.connection = connection
            return connection
        }
    }

    private static func releaseConnection(_ connection: NSXPCConnection) {
        shared.lock.withLock { _ in
            guard shared.connection === connection else { return }
            shared.connection?.invalidate()
            shared.connection = nil
        }
    }

    private static func run<T>(timeout: TimeInterval, completion: @escaping @Sendable (Result<T, Error>) -> Void,
                               call: @escaping @Sendable (HallpassControl, @escaping (Data) -> Void) -> Void,
                               decode: @escaping @Sendable (Data) throws -> T) {
        nonisolated(unsafe) let connection = borrowConnection()
        let done = Mutex(false)
        var timeoutWork: DispatchWorkItem!
        func finish(_ outcome: Result<T, Error>) {
            guard done.withLock({ old in defer { old = true }; return !old }) else { return }
            timeoutWork.cancel()
            switch outcome {
            case .success: break
            case .failure: releaseConnection(connection)
            }
            completion(outcome)
        }
        timeoutWork = DispatchWorkItem { finish(.failure(ClientError.timeout)) }
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in finish(.failure(error)) }
        guard let control = proxy as? HallpassControl else { return finish(.failure(ClientError.badReply)) }
        let reply: (Data) -> Void = { data in
            do { finish(.success(try decode(data))) }
            catch { finish(.failure(ClientError.badReply)) }
        }
        call(control, reply)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timeoutWork)
    }

    static func fetch(refresh: Bool) async -> Outcome {
        await withCheckedContinuation { continuation in
            fetch(refresh: refresh) { continuation.resume(returning: $0) }
        }
    }

    static func fetchAlerts(since sequence: UInt64) async -> AlertOutcome {
        await withCheckedContinuation { continuation in
            fetchAlerts(since: sequence) { continuation.resume(returning: $0) }
        }
    }

    static func fetchBlocking(refresh: Bool) -> Outcome {
        let result = Mutex<Outcome?>(nil)
        let semaphore = DispatchSemaphore(value: 0)
        fetch(refresh: refresh) { outcome in
            result.withLock { $0 = outcome }
            semaphore.signal()
        }
        semaphore.wait()
        return result.withLock { $0 } ?? .failure(ClientError.timeout)
    }
}