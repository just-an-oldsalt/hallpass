import HallpassCore
import Synchronization

/// What the two providers in this process share.
///
/// The DNS proxy owns the XPC status report. The socket filter adds its
/// counters and its list refresh, so `--status` and `--refresh` cover both.
enum ExtensionHooks {
    static let socketCounters = Mutex<FilterCounters?>(nil)
    static let refreshSockets = Mutex<(@Sendable () async -> Bool)?>(nil)
}
