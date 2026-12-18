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

    private static func run<T>(timeout: TimeInterval, completion: @escaping @Sendable (Result<T, Error>) -> Void,
                               call: @escaping @Sendable (HallpassControl, @escaping (Data) -> Void) -> Void,
                               decode: @escaping @Sendable (Data) throws -> T) {
        nonisolated(unsafe) let connection = NSXPCConnection(
            machServiceName: ControlChannel.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HallpassControl.self)
        connection.setCodeSigningRequirement(ControlChannel.extensionRequirement)
        connection.resume()

        let done = Mutex(false)
        let finish: @Sendable (Result<T, Error>) -> Void = { outcome in
            guard done.withLock({ old in defer { old = true }; return !old }) else { return }
            connection.invalidate()
            completion(outcome)
        }
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in finish(.failure(error)) }
        guard let control = proxy as? HallpassControl else { return finish(.failure(ClientError.badReply)) }
        let reply: (Data) -> Void = { data in
            do { finish(.success(try decode(data))) }
            catch { finish(.failure(ClientError.badReply)) }
        }
        call(control, reply)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(.failure(ClientError.timeout)) }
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