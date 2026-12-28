// Only the app from GitHub updates itself. The App Store updates its own apps, and a build
// from source has a local signature that no download would match.
#if SELF_UPDATING
import AppKit
import Sparkle

/// Checks GitHub once a day, downloads a new version in the background and installs it
/// at a quiet moment. Sparkle refuses an update that isn't signed with the project's key.
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate {
    private static let quietSecondsBeforeInstalling = 60
    private let reader: Reader
    private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self,
                                                               userDriverDelegate: nil)
    private var installation: Task<Void, Error>?

    /// Returns nil in a trial build without the project's public key, which could not verify updates.
    init?(reader: Reader) {
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return nil }
        self.reader = reader
        super.init()
        controller.startUpdater()
    }

    @objc func checkForUpdates(_ sender: Any?) {
        // A menu bar app has to come forward for its window to be seen.
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(sender)
    }

    // Installing restarts the app. A menu bar app rarely quits, so don't wait for that.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock install: @escaping () -> Void) -> Bool {
        installation?.cancel()
        installation = Task { [reader] in
            var quietSeconds = 0
            while quietSeconds < Self.quietSecondsBeforeInstalling {
                try await Task.sleep(for: .seconds(1))
                quietSeconds = reader.canRestartUnnoticed ? quietSeconds + 1 : 0
            }
            install()
        }
        return true
    }
}
#endif
