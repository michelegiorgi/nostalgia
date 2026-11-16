import Observation
import Sparkle

/// Sparkle, reading the appcast attached to the latest GitHub release; see docs/adr/0014-updates.md.
/// A debug build does not start it, so it never offers a release over the build being worked on.
@MainActor @Observable
final class Updater {
    private let controller: SPUStandardUpdaterController
    private var observation: NSKeyValueObservation?

    private(set) var canCheckForUpdates = false

    var checksAutomatically: Bool {
        get {
            access(keyPath: \.checksAutomatically)
            return controller.updater.automaticallyChecksForUpdates
        }
        set {
            withMutation(keyPath: \.checksAutomatically) {
                controller.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    init() {
        #if DEBUG
        let starts = false
        #else
        let starts = true
        #endif
        controller = SPUStandardUpdaterController(startingUpdater: starts, updaterDelegate: nil, userDriverDelegate: nil)
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            MainActor.assumeIsolated { self?.canCheckForUpdates = value }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
