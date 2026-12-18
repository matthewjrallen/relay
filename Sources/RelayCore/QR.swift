import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public struct Payload: Equatable, Sendable {
    public let text: String

    public init(_ text: String) { self.text = text }

    public var webURL: URL? {
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        return components.url
    }

    public var type: String { webURL == nil ? "Text" : "URL" }
}

public enum Correction: String, CaseIterable, Sendable {
    case low = "L", medium = "M", quartile = "Q", high = "H"

    public var title: String {
        switch self {
        case .low: "Low (7%)"
        case .medium: "Medium (15%)"
        case .quartile: "Quartile (25%)"
        case .high: "High (30%)"
        }
    }

    public var byteLimit: Int {
        switch self {
        case .low: 2953
        case .medium: 2331
        case .quartile: 1663
        case .high: 1273
        }
    }
}

public enum QRError: LocalizedError, Equatable {
    case empty, capacity(Int), generation, unreadableImage, noCode, unsupportedPayload

    public var errorDescription: String? {
        switch self {
        case .empty: "Enter some text to create a QR code."
        case .capacity(let limit): "This text is too large for one QR code. Shorten it or lower error correction in Settings. The current limit is \(limit) UTF-8 bytes."
        case .generation: "A QR code couldn’t be generated for this content."
        case .unreadableImage: "This image couldn’t be read. Try a PNG, JPEG, HEIC, or TIFF."
        case .noCode: "No QR code found. Try an image with a sharper, unobstructed code."
        case .unsupportedPayload: "A QR code was found, but it doesn’t contain supported text."
        }
    }
}

public struct QRCode: Sendable {
    public static let quietZone = 4
    public let modules: CGImage
    public var side: Int { modules.width }
    public var fullSide: Int { side + 2 * Self.quietZone }
    public var isDense: Bool { side >= 69 }

    public func raster(size: Int) -> CGImage? {
        let scale = size / fullSide
        guard scale > 0, let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        let inset = (size - side * scale) / 2
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.draw(modules, in: CGRect(x: inset, y: inset, width: side * scale, height: side * scale))
        return context.makeImage()
    }

    public func png(size: Int) -> Data? {
        guard let image = raster(size: size) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

public enum QR {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    public static func generate(_ text: String, correction: Correction = .medium) throws -> QRCode {
        guard !text.isEmpty else { throw QRError.empty }
        let message = Data(text.utf8)
        guard message.count <= correction.byteLimit else { throw QRError.capacity(correction.byteLimit) }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = message
        filter.correctionLevel = correction.rawValue
        guard let image = filter.outputImage,
              let raster = context.createCGImage(image, from: image.extent) else { throw QRError.generation }
        // Core Image emits a one-module border. The renderer adds ISO's four-module quiet zone.
        guard let cropped = raster.cropping(to: CGRect(x: 1, y: 1, width: raster.width - 2, height: raster.height - 2)),
              cropped.width >= 21, cropped.width % 4 == 1 else { throw QRError.generation }
        return QRCode(modules: cropped)
    }

    public static func decode(_ data: Data) throws -> [Payload] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw QRError.unreadableImage }
        return try decode(source)
    }

    public static func decode(file: URL) throws -> [Payload] {
        guard file.isFileURL, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else {
            throw QRError.unreadableImage
        }
        return try decode(source)
    }

    private static func decode(_ source: CGImageSource) throws -> [Payload] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 8192,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw QRError.unreadableImage
        }
        return try decode(image)
    }

    public static func decode(_ image: CGImage) throws -> [Payload] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let results = request.results, !results.isEmpty else { throw QRError.noCode }
        let payloads = results.sorted {
            if $0.boundingBox.midY != $1.boundingBox.midY { return $0.boundingBox.midY > $1.boundingBox.midY }
            return $0.boundingBox.midX < $1.boundingBox.midX
        }.compactMap { result -> Payload? in
            // Vision may infer a legacy encoding for byte-mode text without ECI.
            let text = result.payloadData.flatMap { String(data: $0, encoding: .utf8) }
                ?? result.payloadStringValue
            return text.map(Payload.init)
        }
        guard !payloads.isEmpty else { throw QRError.unsupportedPayload }
        return payloads
    }
}
