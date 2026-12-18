import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = output.appending(path: "Relay.iconset", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func glyph(_ ctx: CGContext, tint: CGColor, menu: Bool) {
    ctx.setStrokeColor(tint)
    ctx.setFillColor(tint)
    ctx.setLineWidth(menu ? 59 : 48)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    for (x, y) in [(false, false), (true, false), (false, true), (true, true)] {
        ctx.saveGState()
        ctx.translateBy(x: x ? 640 : 0, y: y ? 640 : 0)
        ctx.scaleBy(x: x ? -1 : 1, y: y ? -1 : 1)
        ctx.move(to: CGPoint(x: 76, y: 204))
        ctx.addLine(to: CGPoint(x: 76, y: 108))
        ctx.addQuadCurve(to: CGPoint(x: 108, y: 76), control: CGPoint(x: 76, y: 76))
        ctx.addLine(to: CGPoint(x: 204, y: 76))
        ctx.strokePath()
        ctx.restoreGState()
    }
    let boxes = [(189, 189, 113, 23), (338, 189, 113, 23), (189, 338, 113, 23)]
        + (menu ? [(352, 352, 85, 18)] : [(338, 338, 53, 13), (398, 398, 53, 13)])
    for (x, y, side, radius) in boxes {
        let box = CGRect(x: x, y: y, width: side, height: side)
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: CGFloat(radius), cornerHeight: CGFloat(radius), transform: nil))
        ctx.fillPath()
    }
}

func writeIcon(_ pixels: Int, _ file: URL) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    let tile = CGRect(x: 112, y: 112, width: 800, height: 800)
    let shape = CGPath(roundedRect: tile, cornerWidth: 174, cornerHeight: 174, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 25, color: CGColor(gray: 0, alpha: 0.23))
    ctx.addPath(shape)
    ctx.setFillColor(color(0.8, 0.83, 0.86))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let tones = [color(0.70, 0.75, 0.80), color(0.83, 0.87, 0.90), color(0.97, 0.98, 0.99)]
    let gradient = CGGradient(colorsSpace: space, colors: tones as CFArray, locations: [0, 0.63, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 560, y: 112), end: CGPoint(x: 380, y: 912), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.56))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.translateBy(x: 224, y: 800)
    ctx.scaleBy(x: 0.9, y: -0.9)
    glyph(ctx, tint: color(0.15, 0.20, 0.26), menu: false)
    let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
}

var media = CGRect(x: 0, y: 0, width: 18, height: 18)
let pdf = CGContext(output.appending(path: "MenuIcon.pdf") as CFURL, mediaBox: &media, nil)!
pdf.beginPDFPage(nil)
pdf.translateBy(x: 0, y: 18)
pdf.scaleBy(x: 18 / 640, y: -18 / 640)
glyph(pdf, tint: CGColor(gray: 0, alpha: 1), menu: true)
pdf.endPDFPage()
pdf.closePDF()

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        writeIcon(points * scale, iconset.appending(path: "icon_\(points)x\(points)\(suffix).png"))
    }
}
writeIcon(256, output.appending(path: "icon.png"))
