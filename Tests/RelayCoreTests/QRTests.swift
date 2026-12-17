import CoreGraphics
import Foundation
import RelayCore

@main
struct QRTests {
    @MainActor
    static func main() throws {
        let tests = QRTests()
        try tests.testRoundTrip()
        tests.testPayloadType()
        try tests.testCapacity()
        try tests.testCleanQuietZoneAndIntegerScaling()
        try tests.testDecodeFileAndMultipleCodes()
        try tests.testDecodeErrors()
        try tests.testPreferencesAndUpdateChannels()
        print("Passed seven QR and preferences test groups.")
    }

    func testRoundTrip() throws {
        let examples = [
            "Plain text",
            "https://example.com/a%20b?x=%2B#fragment",
            "你好，世界 🌍 👩🏾‍💻 café",
            "Line one\r\nLine two\n\tLine three\n",
            "   ",
            "e\u{0301} and é"
        ]
        for text in examples {
            let code = try QR.generate(text)
            let data = try unwrap(code.png(size: 1024))
            let decoded = try QR.decode(data)
            let result = try unwrap(decoded.first)
            check(decoded.count == 1)
            equal(Array(result.text.utf8), Array(text.utf8), text)
        }
    }

    func testPayloadType() {
        check(Payload("https://example.com/a?b=2").type == "URL")
        check(Payload("HTTP://example.com").webURL != nil)
        check(Payload("https://例え.テスト").webURL != nil)
        for text in [" https://example.com", "https://a.test\n", "javascript:alert(1)",
                     "file:///tmp/a", "https://user:pass@example.com", "https://"] {
            check(Payload(text).webURL == nil)
        }
    }

    func testCapacity() throws {
        expectError(try QR.generate("")) { equal($0 as? QRError, .empty) }
        for correction in Correction.allCases {
            let bytes = String(repeating: "x", count: correction.byteLimit)
            let code = try QR.generate(bytes, correction: correction)
            check(code.side == 177)
            check(code.isDense)
            expectError(try QR.generate(bytes + "🙂", correction: correction)) {
                equal($0 as? QRError, .capacity(correction.byteLimit))
            }
        }
    }

    func testCleanQuietZoneAndIntegerScaling() throws {
        let code = try QR.generate("Quiet.")
        let factor = 7
        let size = code.fullSide * factor + 3
        let image = try unwrap(code.raster(size: size))
        let data = try unwrap(image.dataProvider?.data)
        let bytes = try unwrap(CFDataGetBytePtr(data))
        let leading = QRCode.quietZone * factor + 1
        let top = size - leading - factor * code.side
        for y in 0 ..< size {
            for x in 0 ..< size {
                let pixel = bytes[y * image.bytesPerRow + x]
                precondition(pixel == 0 || pixel == 255)
                if x < leading || y < top || x >= leading + factor * code.side || y >= top + factor * code.side {
                    check(pixel == 255)
                }
            }
        }
        check(bytes[top * image.bytesPerRow + leading] == 0)
        check(bytes[(top + factor) * image.bytesPerRow + leading + factor] == 255)
    }

    func testDecodeFileAndMultipleCodes() throws {
        let context = try unwrap(CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        for (index, message) in ["First", "https://example.com"].enumerated() {
            let image = try unwrap(QR.generate(message).raster(size: 400))
            context.draw(image, in: CGRect(x: index * 400, y: 0, width: 400, height: 400))
        }
        let image = try unwrap(context.makeImage())
        check(Set(try QR.decode(image).map(\.text)) == ["First", "https://example.com"])

        let data = try unwrap(QR.generate("From a file").png(size: 512))
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        check(try QR.decode(file: url) == [Payload("From a file")])
    }

    func testDecodeErrors() throws {
        expectError(try QR.decode(Data([1, 2, 3]))) { equal($0 as? QRError, .unreadableImage) }
        let context = try unwrap(CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        let image = try unwrap(context.makeImage())
        expectError(try QR.decode(image)) { equal($0 as? QRError, .noCode) }
    }

    @MainActor func testPreferencesAndUpdateChannels() throws {
        let suite = "relay-tests-\(UUID())"
        let defaults = try unwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Preferences(defaults: defaults)
        check(settings.channel == .stable)
        check(settings.channel.allowedChannels.isEmpty)
        check(settings.autoLoad && settings.alwaysOnTop && !settings.clearOnDismiss)
        settings.channel = .prerelease
        settings.correction = .high
        settings.clearOnDismiss = true
        settings.exportSize = 2048
        settings.floating = .followRelay
        let restored = Preferences(defaults: defaults)
        check(restored.channel.allowedChannels == ["prerelease"])
        check(restored.correction == .high && restored.clearOnDismiss && restored.exportSize == 2048)
        check(restored.floating == .followRelay)
        restored.restoreAdvancedDefaults()
        check(restored.channel == .prerelease)
        check(restored.correction == .medium && !restored.clearOnDismiss && restored.exportSize == 1024)
    }
}

private func check(_ condition: Bool, file: StaticString = #fileID, line: UInt = #line) {
    precondition(condition, "Assertion failed", file: file, line: line)
}

private func unwrap<Value>(_ value: Value?, file: StaticString = #fileID, line: UInt = #line) throws -> Value {
    guard let value else { preconditionFailure("Unexpected nil", file: file, line: line) }
    return value
}

private func equal<Value: Equatable>(_ actual: Value, _ expected: Value, _ message: String = "",
                                      file: StaticString = #fileID, line: UInt = #line) {
    precondition(actual == expected, "\(actual) differs from \(expected) \(message)", file: file, line: line)
}

private func expectError<Value>(_ work: @autoclosure () throws -> Value, _ verify: (Error) -> Void,
                                file: StaticString = #fileID, line: UInt = #line) {
    do {
        _ = try work()
        preconditionFailure("Expected an error", file: file, line: line)
    } catch { verify(error) }
}
