import Foundation
import Observation
import Sparkle

/// Sparkle, reading the appcast attached to the latest GitHub release; see docs/adr/0014-updates.md.
/// A debug build does not start it, so it never offers a release over the build being worked on.
@MainActor @Observable
final class Updater {
    /// What the last check found. Unknown before a check ends and after one fails, and always in a debug build.
    enum Status: Equatable {
        case unknown
        case checking
        case upToDate
        case available(String)
    }

    private let controller: SPUStandardUpdaterController
    /// Sparkle keeps its delegate weakly.
    private let probe = UpdateProbe()
    private let starts: Bool
    private var observation: NSKeyValueObservation?

    private(set) var canCheckForUpdates = false
    private(set) var status = Status.unknown

    /// The version this copy is, as About Nostalgia shows it.
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"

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
        self.starts = starts
        controller = SPUStandardUpdaterController(startingUpdater: starts, updaterDelegate: probe, userDriverDelegate: nil)
        probe.found = { [weak self] version in self?.status = .available(version) }
        probe.notFound = { [weak self] in self?.status = .upToDate }
        probe.failed = { [weak self] in
            if self?.status == .checking { self?.status = .unknown }
        }
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            MainActor.assumeIsolated { self?.canCheckForUpdates = value }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Asks the appcast whether a newer version is out, without showing anything. Every check, this one, the daily one,
    /// and Check for Updates…, sets `status`.
    func probeForUpdates() {
        let updater = controller.updater
        guard starts, !updater.sessionInProgress else { return }
        status = .checking
        updater.checkForUpdateInformation()
    }
}

/// Tells the updater what each check found. Sparkle calls it on the main thread.
private final class UpdateProbe: NSObject, SPUUpdaterDelegate {
    var found: @MainActor (String) -> Void = { _ in }
    var notFound: @MainActor () -> Void = {}
    var failed: @MainActor () -> Void = {}

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        MainActor.assumeIsolated { found(version) }
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        MainActor.assumeIsolated { notFound() }
    }

    /// No update found ends the cycle with an error too; it was handled above.
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        guard let error = error as NSError?, error.code != Int(SUError.noUpdateError.rawValue) else { return }
        MainActor.assumeIsolated { failed() }
    }
}
