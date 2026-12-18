import AppKit
import Observation
import RelayCore
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
final class RelayController: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private let preferences = Preferences()
    private lazy var model = RelayModel(preferences: preferences)
    private lazy var updates = Updates(preferences: preferences)
    private let shortcuts = Shortcuts()
    private let login = LoginItem()
    private let popover = NSPopover()
    private var previousApplication: NSRunningApplication?
    private var restoreFocus = false
    private var escapeMonitor: Any?
    private weak var presentedPopoverWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var floating: QRPanel?
    private var accessoryPanel: NSSavePanel?
    private var dropProgress: Progress?
    private var dropID = UUID()

    static func main() {
        let app = NSApplication.shared
        let controller = RelayController()
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            let image = Bundle.main.url(forResource: "MenuIcon", withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
            image?.isTemplate = true
            button.image = image
            if image == nil { button.title = "Relay" }
            button.setAccessibilityLabel("Relay")
            button.toolTip = "Relay · Right-click for Settings"
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        popover.behavior = .transient
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: RelayView(model: model, controller: self))
        shortcuts.perform = { [weak self] in self?.invoke($0) }
        updates.present = { [weak self] in
            self?.popover.close()
            NSApp.activate()
        }
        updates.start()
    }

    private func makeRelayMenu() -> NSMenu {
        let application = NSMenu(title: "Relay")
        let settings = application.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        application.addItem(.separator())
        let quit = application.addItem(withTitle: "Quit Relay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        return application
    }

    private func installMenu() {
        let main = NSMenu()
        let applicationItem = NSMenuItem()
        main.addItem(applicationItem)
        main.setSubmenu(makeRelayMenu(), for: applicationItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(editItem)
        main.setSubmenu(edit, for: editItem)
        NSApp.mainMenu = main
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        invoke(.open)
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        login.refresh()
        if popover.isShown, accessoryPanel == nil, floating?.isKeyWindow != true {
            popover.contentViewController?.view.window?.makeKey()
        }
    }
    func applicationWillTerminate(_ notification: Notification) { shortcuts.stop() }

    @objc private func statusButtonClicked(_ button: NSStatusBarButton) {
        guard accessoryPanel == nil else { return }
        let event = NSApp.currentEvent
        let isControlClick = event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true
        if event?.type == .rightMouseUp || isControlClick {
            popover.performClose(nil)
            let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            makeRelayMenu().popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
        } else {
            invoke(.open)
        }
    }

    private func invoke(_ action: ShortcutAction) {
        guard accessoryPanel == nil else { return }
        switch action {
        case .open:
            if popover.isShown { dismissPopover(); return }
            model.select(.quick)
            if preferences.autoLoad { model.loadQuick() }
        case .generate: model.loadQuick()
        case .decode: decodeClipboard()
        }
        guard let button = statusItem?.button else { return }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !popover.isShown {
            let frontmost = NSWorkspace.shared.frontmostApplication
            previousApplication = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : frontmost
            if !NSApp.isActive { NSApp.activate() }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            alignPopoverWithMenuBar()
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidShow(_ notification: Notification) {
        if let window = popover.contentViewController?.view.window {
            presentedPopoverWindow = window
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(popoverWindowGeometryDidChange(_:)),
                               name: NSWindow.didMoveNotification, object: window)
            center.addObserver(self, selector: #selector(popoverWindowGeometryDidChange(_:)),
                               name: NSWindow.didResizeNotification, object: window)
            alignPopoverWithMenuBar()
            window.makeKey()
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53,
                  event.window === self.popover.contentViewController?.view.window,
                  self.accessoryPanel == nil else { return event }
            self.dismissPopover()
            return nil
        }
    }

    @objc private func popoverWindowGeometryDidChange(_ notification: Notification) {
        alignPopoverWithMenuBar()
    }

    private func alignPopoverWithMenuBar() {
        guard popover.isShown,
              let window = popover.contentViewController?.view.window,
              let statusWindow = statusItem?.button?.window, let screen = statusWindow.screen,
              statusWindow.frame.maxY >= screen.frame.maxY - 1 else { return }

        // Keep AppKit's horizontal placement and arrow. Some menu bars leave
        // an extra vertical gap, including when AppKit resizes the popover.
        let menuBottom = statusWindow.frame.minY
        let frame = window.frame
        guard menuBottom - frame.maxY > 12 else { return }
        window.setFrameOrigin(NSPoint(x: frame.minX, y: menuBottom - frame.height - 2))
    }

    private func dismissPopover() {
        restoreFocus = true
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        if let window = presentedPopoverWindow {
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didMoveNotification, object: window)
            center.removeObserver(self, name: NSWindow.didResizeNotification, object: window)
        }
        presentedPopoverWindow = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        invalidateDrop()
        if preferences.clearOnDismiss {
            model.clearAll()
            closeFloating()
        } else if preferences.floating == .followRelay {
            closeFloating()
        }
        if restoreFocus, NSApp.isActive, let previousApplication, !previousApplication.isTerminated,
           floating?.isKeyWindow != true, settingsWindow?.isKeyWindow != true {
            NSApp.yieldActivation(to: previousApplication)
            previousApplication.activate()
        }
        previousApplication = nil
        restoreFocus = false
    }

    @objc func showSettings() {
        popover.performClose(nil)
        let window: NSWindow
        if let settingsWindow { window = settingsWindow }
        else {
            window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(preferences: preferences, shortcuts: shortcuts, updates: updates, login: login)
            ))
            window.title = "Relay Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func clearCurrent() {
        if model.mode == .decode { invalidateDrop() }
        model.clearCurrent()
        if model.mode != .decode { closeFloating() }
    }

    func copyText(_ text: String) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        model.notice = clipboard.setString(text, forType: .string) ? "Content copied." : "Couldn’t write to the clipboard."
    }

    @discardableResult
    func copy(_ code: DisplayCode) -> String {
        let message: String
        if let png = code.qr.png(size: preferences.exportSize) {
            let clipboard = NSPasteboard.general
            clipboard.clearContents()
            message = clipboard.setData(png, forType: .png) ? "QR image copied." : "Couldn’t write to the clipboard."
        } else {
            message = "Couldn’t create the PNG image."
        }
        model.notice = message
        return message
    }

    func export(_ code: DisplayCode, from window: NSWindow? = nil, completion: ((String) -> Void)? = nil) {
        guard let data = code.qr.png(size: preferences.exportSize) else {
            model.notice = "Couldn’t create the PNG image."
            completion?(model.notice ?? "")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Relay QR.png"
        present(panel, from: window) { [weak self] in
            guard let url = panel.url else { return }
            let message: String
            do {
                try data.write(to: url, options: .atomic)
                message = "QR image exported."
            } catch {
                message = "Couldn’t save the QR image. Choose a writable location and try again."
            }
            self?.model.notice = message
            completion?(message)
        }
    }

    func decodeClipboard() {
        invalidateDrop()
        model.decodeClipboard()
    }

    func importImage() {
        invalidateDrop()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        present(panel) { [weak self] in
            if let file = panel.url { self?.model.decode(file: file) }
        }
    }

    private func present(_ panel: NSSavePanel, from window: NSWindow? = nil, accepted: @escaping () -> Void) {
        guard accessoryPanel == nil else { return }
        accessoryPanel = panel
        popover.behavior = .applicationDefined
        let complete: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            self.accessoryPanel = nil
            self.popover.behavior = .transient
            if response == .OK { accepted() }
            if self.popover.isShown { self.popover.contentViewController?.view.window?.makeKey() }
        }
        NSApp.activate()
        if let window { panel.beginSheetModal(for: window, completionHandler: complete) }
        else { panel.begin(completionHandler: complete) }
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileType = UTType.fileURL.identifier
        guard let provider = providers.first else { return false }
        invalidateDrop()
        let id = dropID
        if provider.hasItemConformingToTypeIdentifier(fileType) {
            dropProgress = provider.loadDataRepresentation(forTypeIdentifier: fileType) { [weak self] data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                Task { @MainActor in
                    guard let self, self.dropID == id else { return }
                    if let url, url.isFileURL { self.model.decode(file: url) }
                    else { self.model.failImport() }
                }
            }
        } else if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
            dropProgress = provider.loadDataRepresentation(forTypeIdentifier: type) { [weak self] data, _ in
                Task { @MainActor in
                    guard let self, self.dropID == id else { return }
                    if let data { self.model.decode(data: data) }
                    else { self.model.failImport() }
                }
            }
        } else { return false }
        return true
    }

    private func invalidateDrop() {
        dropProgress?.cancel()
        dropProgress = nil
        dropID = UUID()
    }

    func enlarge(_ code: DisplayCode) {
        closeFloating(clear: false)
        let panel = QRPanel(contentRect: NSRect(x: 0, y: 0, width: 466, height: 510),
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "Relay QR Code"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.level = preferences.alwaysOnTop ? .floating : .normal
        panel.contentView = NSHostingView(rootView: FloatingView(code: code, preferences: preferences, controller: self))
        panel.contentMinSize = NSSize(width: 375, height: 385)
        let pointer = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            let width = min(panel.frame.width, area.width)
            let height = min(panel.frame.height, area.height)
            panel.setFrame(NSRect(x: area.midX - width / 2, y: area.midY - height / 2,
                                  width: width, height: height), display: false)
        }
        floating = panel
        // Keep the popover available while handing keyboard focus to the nonactivating panel.
        let behaviour = popover.behavior
        popover.behavior = .applicationDefined
        panel.makeKeyAndOrderFront(nil)
        popover.behavior = behaviour
    }

    private func closeFloating(clear: Bool = true) {
        if !clear { floating?.delegate = nil }
        floating?.close()
        floating = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? QRPanel, panel === floating else { return }
        floating = nil
        if preferences.clearOnDismiss { model.clearAll() }
    }

    func setFloatingLevel(_ onTop: Bool) { floating?.level = onTop ? .floating : .normal }
    var floatingWindow: NSWindow? { floating }
}

final class QRPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close() }
        else { super.keyDown(with: event) }
    }
}

@MainActor @Observable
final class FloatingFeedback {
    var notice: String?
}

struct FloatingView: View {
    let code: DisplayCode
    @Bindable var preferences: Preferences
    let controller: RelayController
    private let feedback = FloatingFeedback()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            QRImage(code: code.qr)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            PayloadPreview(payload: code.payload)
            if let notice = feedback.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("Copy QR") { feedback.notice = controller.copy(code) }
                Button("Export…") { controller.export(code, from: controller.floatingWindow) { feedback.notice = $0 } }
                Spacer()
                Toggle("Always on Top", isOn: $preferences.alwaysOnTop)
            }
        }
        .padding(16)
        .onChange(of: preferences.alwaysOnTop) { _, enabled in controller.setFloatingLevel(enabled) }
        .onExitCommand { controller.floatingWindow?.close() }
    }
}
