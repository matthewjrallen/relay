import AppKit
import RelayCore
import SwiftUI
import UniformTypeIdentifiers

struct QRImage: View {
    let code: QRCode
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let pixels = Int((side * displayScale).rounded(.down))
            if let image = code.raster(size: pixels) {
                Image(decorative: image, scale: displayScale)
                    .interpolation(.none)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Generated QR code")
    }
}

struct PayloadPreview: View {
    let payload: Payload

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(payload.type, systemImage: payload.webURL == nil ? "text.alignleft" : "link")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            ScrollView {
                Text(verbatim: String(payload.text.prefix(2_000)))
                    .textSelection(.enabled)
                    .lineLimit(nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 4)
            }
            .defaultScrollAnchor(.top)
            .frame(maxHeight: 68)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RelayView: View {
    @Bindable var model: RelayModel
    let controller: RelayController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Mode", selection: Binding(get: { model.mode }, set: { model.select($0) })) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Menu {
                    Button("Settings…") { controller.showSettings() }
                        .keyboardShortcut(",", modifiers: .command)
                    Button("Quit Relay") { NSApp.terminate(nil) }
                        .keyboardShortcut("q", modifiers: .command)
                } label: {
                    Label("Relay menu", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            switch model.mode {
            case .quick: quick
            case .create: create
            case .decode: decode
            }

            if let notice = model.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(16)
        .frame(width: model.code?.qr.isDense == true ? 408 : 348)
        .onChange(of: model.preferences.correction) { model.generate() }
    }

    private var quick: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.quick.isEmpty {
                empty("Clipboard to QR", message: model.clipboardMessage, symbol: "clipboard")
            } else {
                generated(Payload(model.quick))
            }
            HStack {
                Button("Refresh Clipboard", systemImage: "arrow.clockwise") { model.loadQuick() }
                Spacer()
                if !model.quick.isEmpty { Button("Clear") { controller.clearCurrent() } }
            }
        }
    }

    private var create: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Text or URL").font(.subheadline.weight(.medium))
            TextEditor(text: Binding(get: { model.draft }, set: { model.setDraft($0) }))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 75)
                .background(.background, in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                .accessibilityLabel("Text or URL")
            HStack {
                Button("Paste", systemImage: "clipboard", action: model.pasteDraft)
                Spacer()
                if !model.draft.isEmpty {
                    Text(Payload(model.draft).type).font(.caption).foregroundStyle(.secondary)
                    Button("Clear") { controller.clearCurrent() }
                }
            }
            if !model.draft.isEmpty { generated(nil) }
        }
    }

    @ViewBuilder private func generated(_ preview: Payload?) -> some View {
        if let code = model.code {
            let side: CGFloat = code.qr.isDense ? 310 : 232
            QRImage(code: code.qr)
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity)
            if code.qr.isDense {
                Label("Dense QR code. Enlarge it if scanning is difficult.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if let error = model.generationError {
            Label(error, systemImage: "exclamationmark.triangle")
                .font(.callout)
        }
        if let preview { PayloadPreview(payload: preview) }
        if let code = model.code {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button("Copy QR", systemImage: "document.on.document") { controller.copy(code) }
                    Button("Export…", systemImage: "square.and.arrow.up") { controller.export(code) }
                    Spacer(minLength: 0)
                    Button("Enlarge", systemImage: "arrow.up.left.and.arrow.down.right") { controller.enlarge(code) }
                }
                .buttonStyle(.glass)
            }
        }
    }

    private var decode: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 8) {
                if model.decoding {
                    ProgressView().controlSize(.small)
                    Text("Reading image…").font(.callout)
                } else {
                    Image(systemName: "qrcode.viewfinder").font(.title2).foregroundStyle(.secondary)
                    Text("Drop a QR image here").font(.callout.weight(.medium))
                }
                HStack {
                    Button("From Clipboard", action: controller.decodeClipboard)
                    Button("Import Image…") { controller.importImage() }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(model.dropTarget ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.45)),
                        in: .rect(cornerRadius: 12))
            .onDrop(of: [.fileURL, .image], isTargeted: $model.dropTarget) { providers in
                controller.acceptDrop(providers)
            }

            if let error = model.decodeError { Label(error, systemImage: "exclamationmark.circle").font(.callout) }
            if model.results.count > 1 {
                Picker("QR code", selection: Binding(get: { model.selection }, set: { model.selection = $0 })) {
                    ForEach(model.results.indices, id: \.self) { index in
                        let preview = model.results[index].text.prefix(42).replacingOccurrences(of: "\n", with: " ")
                        Text(verbatim: "\(index + 1). \(preview)").tag(index)
                    }
                }
            }
            if let result = model.decoded {
                PayloadPreview(payload: result)
                HStack {
                    Button("Copy Content") { controller.copyText(result.text) }
                    if let url = result.webURL {
                        Button("Open URL") { NSWorkspace.shared.open(url) }
                    }
                    Spacer()
                    Button("Clear") { controller.clearCurrent() }
                }
            } else if model.decoding || model.decodeError != nil {
                Button("Clear") { controller.clearCurrent() }
            }
        }
    }

    private func empty(_ title: String, message: String, symbol: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .frame(minHeight: 165)
    }
}
