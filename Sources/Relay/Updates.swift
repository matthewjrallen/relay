import AppKit
import Observation
import RelayCore
import Sparkle

@MainActor @Observable
final class Updates: NSObject {
    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored var present: (() -> Void)?

    private(set) var automaticChecks = false
    private(set) var automaticDownloads = false
    private(set) var canCheck = false

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        let updater = controller.updater
        observations = [
            updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.automaticChecks = updater.automaticallyChecksForUpdates }
            },
            updater.observe(\.automaticallyDownloadsUpdates, options: [.initial, .new]) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.automaticDownloads = updater.automaticallyDownloadsUpdates }
            },
            updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.canCheck = updater.canCheckForUpdates }
            }
        ]
    }

    func start() { controller.startUpdater() }
    func setAutomaticChecks(_ enabled: Bool) { controller.updater.automaticallyChecksForUpdates = enabled }
    func setAutomaticDownloads(_ enabled: Bool) { controller.updater.automaticallyDownloadsUpdates = enabled }
    func setChannel(_ channel: UpdateChannel) {
        preferences.channel = channel
        controller.updater.resetUpdateCycle()
    }

    func check() {
        present?()
        controller.checkForUpdates(nil)
    }
}

extension Updates: SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> { preferences.channel.allowedChannels }

    func standardUserDriverWillShowModalAlert() { present?() }
    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if handleShowingUpdate { present?() }
    }
}
