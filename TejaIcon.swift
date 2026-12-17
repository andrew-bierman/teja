import AppKit
import Foundation

private func srgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    let r = CGFloat((hex >> 16) & 0xff) / 255.0
    let g = CGFloat((hex >> 8) & 0xff) / 255.0
    let b = CGFloat(hex & 0xff) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

private func renderBitmap(pixels: Int, draw: (CGContext, CGFloat) -> Void) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high
    cg.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    draw(cg, CGFloat(pixels))
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

private func drawTile(
    in cg: CGContext,
    rect: CGRect,
    cornerRadius: CGFloat,
    topHex: UInt32,
    bottomHex: UInt32
) {
    let path = CGPath(
        roundedRect: rect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    cg.saveGState()
    cg.addPath(path)
    cg.clip()

    let colors = [srgb(topHex).cgColor, srgb(bottomHex).cgColor] as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: colors,
        locations: [0.0, 1.0]
    ) {
        // CoreGraphics origin is bottom-left: topHex at maxY, bottomHex at minY.
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Subtle matte ceramic top specular highlight
    let highlightRect = CGRect(
        x: rect.minX + cornerRadius * 0.15,
        y: rect.maxY - rect.height * 0.065,
        width: rect.width - cornerRadius * 0.30,
        height: rect.height * 0.055
    )
    let highlightPath = CGPath(
        roundedRect: highlightRect,
        cornerWidth: cornerRadius * 0.5,
        cornerHeight: cornerRadius * 0.5,
        transform: nil
    )
    cg.addPath(highlightPath)
    cg.setFillColor(srgb(0xFFFFFF, alpha: 0.14).cgColor)
    cg.fillPath()

    // Subtle inner rim for tactile clay depth
    cg.addPath(path)
    cg.setStrokeColor(srgb(0x7A2710, alpha: 0.18).cgColor)
    cg.setLineWidth(max(1.0, rect.width * 0.012))
    cg.strokePath()
    cg.restoreGState()
}

private func drawMark(in cg: CGContext, box: CGRect) {
    let gap = box.width * 0.056
    let radius = box.width * 0.078
    let leftWidth = (box.width - gap) * 0.475
    let rightWidth = box.width - gap - leftWidth
    let rightHeight = (box.height - gap) * 0.5

    let leftRect = CGRect(
        x: box.minX,
        y: box.minY,
        width: leftWidth,
        height: box.height
    )
    let topRightRect = CGRect(
        x: box.minX + leftWidth + gap,
        y: box.minY + rightHeight + gap,
        width: rightWidth,
        height: rightHeight
    )
    let bottomRightRect = CGRect(
        x: box.minX + leftWidth + gap,
        y: box.minY,
        width: rightWidth,
        height: rightHeight
    )

    drawTile(in: cg, rect: leftRect, cornerRadius: radius, topHex: 0xE1794D, bottomHex: 0xCF5C34)
    drawTile(in: cg, rect: topRightRect, cornerRadius: radius, topHex: 0xDA6D41, bottomHex: 0xC6522C)
    drawTile(in: cg, rect: bottomRightRect, cornerRadius: radius, topHex: 0xD16136, bottomHex: 0xBC4924)
}

private func drawAppIcon(in cg: CGContext, size: CGFloat) {
    let squircleSize = size * (824.0 / 1024.0)
    let origin = (size - squircleSize) * 0.5
    let squircleRect = CGRect(x: origin, y: origin, width: squircleSize, height: squircleSize)
    let squircleRadius = squircleSize * (185.0 / 824.0)
    let squirclePath = CGPath(
        roundedRect: squircleRect,
        cornerWidth: squircleRadius,
        cornerHeight: squircleRadius,
        transform: nil
    )

    // macOS icon drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -size * 0.014),
        blur: size * 0.028,
        color: srgb(0x000000, alpha: 0.22).cgColor
    )
    cg.addPath(squirclePath)
    cg.setFillColor(srgb(0xFAF5EE).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Warm Apple-style gradient squircle
    cg.saveGState()
    cg.addPath(squirclePath)
    cg.clip()
    let bgColors = [srgb(0xFFFDF9).cgColor, srgb(0xF3ECE3).cgColor] as CFArray
    if let bgGradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: bgColors,
        locations: [0.0, 1.0]
    ) {
        cg.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: squircleRect.midX, y: squircleRect.maxY),
            end: CGPoint(x: squircleRect.midX, y: squircleRect.minY),
            options: []
        )
    }

    // Subtle inner rim highlight
    cg.addPath(squirclePath)
    cg.setStrokeColor(srgb(0xFFFFFF, alpha: 0.85).cgColor)
    cg.setLineWidth(max(1.0, size * 0.004))
    cg.strokePath()
    cg.restoreGState()

    // Foreground terracotta 3-tile mark centered inside the squircle
    let markSize = squircleSize * 0.56
    let markOrigin = (size - markSize) * 0.5
    let markBox = CGRect(x: markOrigin, y: markOrigin, width: markSize, height: markSize)

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -size * 0.006),
        blur: size * 0.014,
        color: srgb(0x6E2710, alpha: 0.16).cgColor
    )
    drawMark(in: cg, box: markBox)
    cg.restoreGState()
}

private func writePNG(pixels: Int, to path: String, draw: (CGContext, CGFloat) -> Void) throws {
    guard let data = renderBitmap(pixels: pixels, draw: draw) else {
        throw NSError(domain: "TejaIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to render \(path)"])
    }
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}

@main
struct TejaIconMain {
    static func main() throws {
        let args = CommandLine.arguments
        var index = 1
        while index < args.count {
            let flag = args[index]
            guard index + 1 < args.count else {
                fputs("Missing path after \(flag)\n", stderr)
                exit(2)
            }
            let target = args[index + 1]
            switch flag {
            case "--mark":
                try writePNG(pixels: 1024, to: target) { cg, size in
                    let margin = size * 0.16
                    drawMark(in: cg, box: CGRect(x: margin, y: margin, width: size - margin * 2, height: size - margin * 2))
                }
            case "--icon":
                try writePNG(pixels: 1024, to: target) { cg, size in
                    drawAppIcon(in: cg, size: size)
                }
            case "--iconset":
                let specs: [(String, Int)] = [
                    ("icon_16x16.png", 16),
                    ("icon_16x16@2x.png", 32),
                    ("icon_32x32.png", 32),
                    ("icon_32x32@2x.png", 64),
                    ("icon_128x128.png", 128),
                    ("icon_128x128@2x.png", 256),
                    ("icon_256x256.png", 256),
                    ("icon_256x256@2x.png", 512),
                    ("icon_512x512.png", 512),
                    ("icon_512x512@2x.png", 1024),
                ]
                for (name, px) in specs {
                    let file = URL(fileURLWithPath: target).appendingPathComponent(name).path
                    try writePNG(pixels: px, to: file) { cg, size in
                        drawAppIcon(in: cg, size: size)
                    }
                }
            default:
                fputs("Unknown option: \(flag)\n", stderr)
                exit(2)
            }
            index += 2
        }
    }
}
