import AppKit
import Observation
import RelayCore
import ServiceManagement
import SwiftUI

@MainActor @Observable
final class LoginItem {
    private(set) var enabled = false
    private(set) var awaitingApproval = false
    private(set) var error: String?

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        awaitingApproval = status == .requiresApproval
    }

    func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "The login item couldn’t be changed. Move Relay to Applications and check Login Items in System Settings."
        }
        refresh()
    }
}

struct ShortcutRecorder: View {
    let action: ShortcutAction
    let shortcuts: Shortcuts
    var body: some View {
        LabeledContent(action.title) {
            HStack {
                Button(shortcuts.recording == action ? "Press Shortcut…" : (shortcuts.values[action]?.title ?? "Record…")) {
                    if shortcuts.recording == action { shortcuts.stopRecording() }
                    else { shortcuts.record(action) }
                }
                .accessibilityLabel("Record \(action.title) shortcut")
                .accessibilityValue(shortcuts.values[action]?.title ?? "Unassigned")
                Button("Remove Shortcut", systemImage: "xmark.circle") {
                    shortcuts.stopRecording()
                    shortcuts.set(nil, for: action)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(shortcuts.values[action] == nil)
            }
        }
        if let message = (shortcuts.recording == action ? shortcuts.recordingMessage : nil) ?? shortcuts.errors[action] {
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let shortcuts: Shortcuts
    let updates: Updates
    let login: LoginItem

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
    private let repository = URL(string: "https://github.com/matthewjrallen/relay")!

    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            shortcutSettings.tabItem { Label("Shortcuts", systemImage: "keyboard") }
            advanced.tabItem { Label("Advanced", systemImage: "slider.horizontal.3") }
            updateSettings.tabItem { Label("Updates", systemImage: "arrow.trianglehead.clockwise.rotate.90") }
            about.tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 520, height: 350)
    }

    private var general: some View {
        Form {
            Toggle("Launch at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
            if login.awaitingApproval {
                Button("Review Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let error = login.error { Text(error).font(.callout).foregroundStyle(.secondary) }
            Toggle("Automatically load clipboard text when opening Relay", isOn: $preferences.autoLoad)
            Picker("Enlarged QR window", selection: $preferences.floating) {
                ForEach(FloatingBehaviour.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Keep enlarged QR window on top", isOn: $preferences.alwaysOnTop)
            Toggle("Clear content when dismissed", isOn: $preferences.clearOnDismiss)
        }
        .formStyle(.grouped)
        .onAppear(perform: login.refresh)
    }

    private var shortcutSettings: some View {
        Form {
            ForEach(ShortcutAction.allCases, id: \.self) { ShortcutRecorder(action: $0, shortcuts: shortcuts) }
            Text("Hyperkey combines Control, Option, Shift and Command.").font(.callout).foregroundStyle(.secondary)
            Button("Restore Default Shortcuts", action: shortcuts.restoreDefaults)
        }
        .formStyle(.grouped)
        .onDisappear(perform: shortcuts.stopRecording)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            shortcuts.stopRecording()
        }
    }

    private var advanced: some View {
        Form {
            Section("QR Images") {
                Picker("Error correction", selection: $preferences.correction) {
                    ForEach(Correction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("PNG export size", selection: $preferences.exportSize) {
                    ForEach(Preferences.exportSizes, id: \.self) { Text("\($0) × \($0) px").tag($0) }
                }
            }
            Section("Privacy") {
                Toggle("Clear content when dismissed", isOn: $preferences.clearOnDismiss)
                Text("QR creation and decoding run on this Mac. Relay keeps content in memory during the session.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Button("Restore Advanced Defaults", action: preferences.restoreAdvancedDefaults)
        }
        .formStyle(.grouped)
    }

    private var updateSettings: some View {
        Form {
            LabeledContent("Installed version", value: "\(version) (\(build))")
            Picker("Update channel", selection: Binding(get: { preferences.channel }, set: { updates.setChannel($0) })) {
                ForEach(UpdateChannel.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Automatically check for updates",
                   isOn: Binding(get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) }))
            Toggle("Automatically download and install updates",
                   isOn: Binding(get: { updates.automaticDownloads }, set: { updates.setAutomaticDownloads($0) }))
                .disabled(!updates.automaticChecks)
            HStack {
                Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
                Spacer()
                Link("Release Notes", destination: repository.appending(path: "releases/tag/v\(version)"))
                Link("GitHub Releases", destination: repository.appending(path: "releases"))
            }
        }
        .formStyle(.grouped)
    }

    private var about: some View {
        VStack(spacing: 9) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Relay").font(.title2.weight(.semibold))
            Text("Version \(version) (\(build))").foregroundStyle(.secondary)
            Text("Developed by Matthew Allen")
            HStack {
                Link("GitHub", destination: repository)
                Link("MIT Licence", destination: repository.appending(path: "blob/main/LICENSE"))
            }
            Text("Software updates powered by Sparkle.").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
