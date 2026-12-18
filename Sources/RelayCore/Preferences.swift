import Foundation
import Observation

public enum UpdateChannel: String, CaseIterable, Sendable {
    case stable, prerelease

    public var title: String { self == .stable ? "Stable" : "Pre-release" }
    // Sparkle includes unchannelled releases in every channel.
    public var allowedChannels: Set<String> { self == .stable ? [] : ["prerelease"] }
}

public enum FloatingBehaviour: String, CaseIterable {
    case keepOpen, followRelay

    public var title: String { self == .keepOpen ? "Keep open until closed" : "Close when Relay is dismissed" }
}

@MainActor @Observable
public final class Preferences {
    public static let exportSizes = [512, 1024, 2048]

    private let defaults: UserDefaults
    public var autoLoad: Bool { didSet { defaults.set(autoLoad, forKey: "AutoLoadClipboard") } }
    public var floating: FloatingBehaviour { didSet { defaults.set(floating.rawValue, forKey: "FloatingBehaviour") } }
    public var alwaysOnTop: Bool { didSet { defaults.set(alwaysOnTop, forKey: "AlwaysOnTop") } }
    public var clearOnDismiss: Bool { didSet { defaults.set(clearOnDismiss, forKey: "ClearOnDismiss") } }
    public var correction: Correction { didSet { defaults.set(correction.rawValue, forKey: "Correction") } }
    public var exportSize: Int { didSet { defaults.set(exportSize, forKey: "ExportSize") } }
    public var channel: UpdateChannel { didSet { defaults.set(channel.rawValue, forKey: "UpdateChannel") } }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoLoad = defaults.object(forKey: "AutoLoadClipboard") as? Bool ?? true
        floating = defaults.string(forKey: "FloatingBehaviour").flatMap(FloatingBehaviour.init) ?? .keepOpen
        alwaysOnTop = defaults.object(forKey: "AlwaysOnTop") as? Bool ?? true
        clearOnDismiss = defaults.bool(forKey: "ClearOnDismiss")
        correction = defaults.string(forKey: "Correction").flatMap(Correction.init) ?? .medium
        let storedSize = defaults.integer(forKey: "ExportSize")
        exportSize = Self.exportSizes.contains(storedSize) ? storedSize : 1024
        channel = defaults.string(forKey: "UpdateChannel").flatMap(UpdateChannel.init) ?? .stable
    }

    public func restoreAdvancedDefaults() {
        correction = .medium
        exportSize = 1024
        clearOnDismiss = false
    }
}
