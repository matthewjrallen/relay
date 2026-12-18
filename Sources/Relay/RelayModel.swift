import AppKit
import Observation
import RelayCore
import UniformTypeIdentifiers

enum Mode: String, CaseIterable {
    case quick = "Quick", create = "Create", decode = "Decode"
}

struct DisplayCode {
    let payload: Payload
    let qr: QRCode
}

@MainActor @Observable
final class RelayModel {
    let preferences: Preferences
    var mode = Mode.quick
    private(set) var quick = ""
    private(set) var draft = ""
    private(set) var code: DisplayCode?
    private(set) var generationError: String?
    private(set) var clipboardMessage = "Copy text or a URL, then refresh from the clipboard."
    private(set) var results: [Payload] = []
    var selection = 0
    private(set) var decodeError: String?
    private(set) var decoding = false
    var notice: String?
    var dropTarget = false

    @ObservationIgnored private var decodeTask: Task<Void, Never>?

    init(preferences: Preferences) { self.preferences = preferences }

    var decoded: Payload? { results.indices.contains(selection) ? results[selection] : nil }

    func select(_ mode: Mode) {
        self.mode = mode
        notice = nil
        generate()
    }

    private func clipboardText() -> String? {
        let clipboard = NSPasteboard.general
        for type in [NSPasteboard.PasteboardType.string, .URL] {
            if let text = clipboard.string(forType: type), !text.isEmpty { return text }
        }
        return nil
    }

    func loadQuick() {
        quick = clipboardText() ?? ""
        clipboardMessage = quick.isEmpty
            ? "The clipboard has no supported text or URL."
            : "Copy text or a URL, then refresh from the clipboard."
        select(.quick)
    }

    func setDraft(_ text: String) {
        draft = text
        notice = nil
        if mode == .create { generate() }
    }

    func pasteDraft() {
        guard let text = clipboardText() else {
            notice = "The clipboard has no supported text or URL."
            return
        }
        setDraft(text)
    }

    func generate() {
        code = nil
        generationError = nil
        guard mode != .decode else { return }
        let text = mode == .quick ? quick : draft
        guard !text.isEmpty else { return }
        do {
            code = DisplayCode(payload: Payload(text), qr: try QR.generate(text, correction: preferences.correction))
        } catch {
            generationError = error.localizedDescription
        }
    }

    func clearCurrent() {
        notice = nil
        switch mode {
        case .quick:
            quick = ""
            clipboardMessage = "Copy text or a URL, then refresh from the clipboard."
            generate()
        case .create: setDraft("")
        case .decode: clearDecode()
        }
    }

    func clearAll() {
        quick = ""
        draft = ""
        clipboardMessage = "Copy text or a URL, then refresh from the clipboard."
        notice = nil
        generate()
        clearDecode()
    }

    func decodeClipboard() {
        select(.decode)
        let clipboard = NSPasteboard.general
        if let type = clipboard.availableType(from: [.png, .tiff, .init(UTType.jpeg.identifier), .init(UTType.heic.identifier)]),
           let data = clipboard.data(forType: type) {
            decode { try QR.decode(data) }
        } else {
            clearDecode()
            decodeError = "Copy an image containing a QR code, then try again."
        }
    }

    func decode(file: URL) { decode { try QR.decode(file: file) } }
    func decode(data: Data) { decode { try QR.decode(data) } }

    func failImport() {
        clearDecode()
        decodeError = QRError.unreadableImage.localizedDescription
    }

    private func clearDecode() {
        decodeTask?.cancel()
        decodeTask = nil
        decoding = false
        results = []
        selection = 0
        decodeError = nil
    }

    private func decode(_ work: @escaping @Sendable () throws -> [Payload]) {
        clearDecode()
        notice = nil
        decoding = true
        let worker = Task.detached(priority: .userInitiated) { try work() }
        decodeTask = Task { [weak self] in
            let outcome = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.decoding = false
            self.decodeTask = nil
            switch outcome {
            case .success(let results): self.results = results
            case .failure(let error):
                self.decodeError = (error as? QRError)?.localizedDescription ?? "The QR code couldn’t be read from this image."
            }
        }
    }
}
