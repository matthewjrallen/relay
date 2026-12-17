import AppKit
import Carbon
import Observation

enum ShortcutAction: String, CaseIterable {
    case open, generate, decode

    var title: String {
        switch self {
        case .open: "Open Relay"
        case .generate: "Generate QR from Clipboard"
        case .decode: "Decode Clipboard Image"
        }
    }

    var defaultShortcut: HotKey {
        let key = switch self {
        case .open: kVK_ANSI_R
        case .generate: kVK_ANSI_G
        case .decode: kVK_ANSI_D
        }
        return HotKey(keyCode: UInt32(key), modifiers: UInt32(cmdKey | controlKey | optionKey | shiftKey))
    }
}

struct HotKey: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(event: NSEvent) {
        var modifiers: Int = 0
        if event.modifierFlags.contains(.command) { modifiers |= cmdKey }
        if event.modifierFlags.contains(.control) { modifiers |= controlKey }
        if event.modifierFlags.contains(.option) { modifiers |= optionKey }
        guard modifiers != 0 else { return nil }
        if event.modifierFlags.contains(.shift) { modifiers |= shiftKey }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers))
    }

    var title: String {
        var prefix = ""
        if modifiers & UInt32(controlKey) != 0 { prefix += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { prefix += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { prefix += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { prefix += "⌘" }
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
            kVK_ForwardDelete: "Forward Delete", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "Home", kVK_End: "End",
            kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_F1: "F1", kVK_F2: "F2",
            kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
            kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"
        ]
        if let name = special[Int(keyCode)] { return prefix + name }
        return prefix + keyLabel
    }

    private var keyLabel: String {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(keyCode)" }
        let layoutData = Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(layoutData) else { return "Key \(keyCode)" }
        var deadKey: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate($0, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           UInt32(kUCKeyTranslateNoDeadKeysMask), &deadKey, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "Key \(keyCode)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

@MainActor @Observable
final class Shortcuts {
    private(set) var values: [ShortcutAction: HotKey] = [:]
    private(set) var errors: [ShortcutAction: String] = [:]

    private(set) var recording: ShortcutAction?
    private(set) var recordingMessage: String?
    @ObservationIgnored private var monitor: Any?

    @ObservationIgnored var perform: ((ShortcutAction) -> Void)?
    @ObservationIgnored private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    @ObservationIgnored private var actions: [UInt32: ShortcutAction] = [:]
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var nextID: UInt32 = 0

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x52454C59 else { return OSStatus(eventNotHandledErr) }
            let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { shortcuts.trigger(id.id) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)

        for action in ShortcutAction.allCases {
            let stored = UserDefaults.standard.object(forKey: key(for: action))
            let combo = (stored as? Data).flatMap { try? JSONDecoder().decode(HotKey.self, from: $0) }
            if stored as? Bool != false { apply(combo ?? action.defaultShortcut, to: action, persist: false) }
        }
    }

    private func trigger(_ id: UInt32) {
        if let action = actions[id] { perform?(action) }
    }

    private func key(for action: ShortcutAction) -> String { "Shortcut.\(action.rawValue)" }

    func set(_ shortcut: HotKey?, for action: ShortcutAction) {
        apply(shortcut, to: action, persist: true)
    }

    private func unregister(_ action: ShortcutAction) {
        if let previous = refs.removeValue(forKey: action) { UnregisterEventHotKey(previous) }
        actions = actions.filter { $0.value != action }
    }

    private func apply(_ shortcut: HotKey?, to action: ShortcutAction, persist: Bool) {
        if let shortcut {
            if values[action] == shortcut, refs[action] != nil {
                errors[action] = nil
                return
            }
            if let other = values.first(where: { $0.key != action && $0.value == shortcut })?.key {
                errors[action] = "Already used by \(other.title)."
                return
            }
            nextID += 1
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                                             EventHotKeyID(signature: 0x52454C59, id: nextID),
                                             GetApplicationEventTarget(), 0, &ref)
            guard status == noErr, let ref, handler != nil else {
                if let ref { UnregisterEventHotKey(ref) }
                if !persist { values[action] = shortcut }
                errors[action] = "Couldn’t register \(shortcut.title). Choose a different shortcut or check other apps and System Settings."
                return
            }
            unregister(action)
            refs[action] = ref
            actions[nextID] = action
            if persist, let data = try? JSONEncoder().encode(shortcut) {
                UserDefaults.standard.set(data, forKey: key(for: action))
            }
        } else {
            unregister(action)
            if persist { UserDefaults.standard.set(false, forKey: key(for: action)) }
        }
        values[action] = shortcut
        errors[action] = nil
    }

    func record(_ action: ShortcutAction) {
        stopRecording()
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == kVK_Escape {
                self.stopRecording()
                return nil
            }
            guard let shortcut = HotKey(event: event) else {
                self.recordingMessage = "Include Command, Control or Option. Press Escape to cancel."
                return nil
            }
            self.set(shortcut, for: action)
            self.stopRecording()
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        recordingMessage = nil
    }

    func restoreDefaults() {
        stopRecording()
        for action in ShortcutAction.allCases {
            unregister(action)
            UserDefaults.standard.removeObject(forKey: key(for: action))
        }
        values.removeAll()
        for action in ShortcutAction.allCases { apply(action.defaultShortcut, to: action, persist: false) }
    }

    func stop() {
        stopRecording()
        for action in ShortcutAction.allCases { unregister(action) }
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
