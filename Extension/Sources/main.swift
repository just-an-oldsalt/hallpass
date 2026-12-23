import Foundation
import NetworkExtension

// A system extension has no run loop of its own. This hands the process to
// NetworkExtension, which instantiates the provider class named in Info.plist.
autoreleasepool {
    // Start the status XPC listener before handing off to NetworkExtension so
    // --status works even when providers are still coming up.
    ControlServer.shared.start()
    NEProvider.startSystemExtensionMode()
}
dispatchMain()
