import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputPath)

let entries: [(tag: String, px: Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

func drawSymbol(
    named name: String,
    pointSize: CGFloat,
    weight: NSFont.Weight,
    color: NSColor,
    centeredAt center: NSPoint
) {
    let baseConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    let colorConfig = NSImage.SymbolConfiguration(paletteColors: [color])
    let config = baseConfig.applying(colorConfig)

    guard let raw = NSImage(systemSymbolName: name, accessibilityDescription: nil),
          let symbol = raw.withSymbolConfiguration(config) else {
        return
    }

    let size = symbol.size
    let rect = NSRect(
        x: center.x - size.width / 2.0,
        y: center.y - size.height / 2.0,
        width: size.width,
        height: size.height
    )
    symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
}

func renderIcon(px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = context

    let s = CGFloat(px)
    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    // ~10% outer padding to match macOS native icon proportions
    let pad = s * 0.098
    let iconRect = NSRect(x: pad, y: pad, width: s - pad * 2.0, height: s - pad * 2.0)
    let cornerRadius = iconRect.width * 0.2237
    let squircle = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle drop shadow
    cg.saveGState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.015)
    shadow.shadowBlurRadius = s * 0.03
    shadow.set()
    NSColor.white.setFill()
    squircle.fill()
    cg.restoreGState()

    // Clip to squircle and draw Apple Music-inspired gradient (#FB5C74 -> #FA233B)
    cg.saveGState()
    squircle.addClip()

    let topColor = NSColor(srgbRed: 251.0 / 255.0, green: 92.0 / 255.0, blue: 116.0 / 255.0, alpha: 1.0)
    let bottomColor = NSColor(srgbRed: 250.0 / 255.0, green: 35.0 / 255.0, blue: 59.0 / 255.0, alpha: 1.0)
    if let gradient = NSGradient(starting: bottomColor, ending: topColor) {
        gradient.draw(in: iconRect, angle: 90.0)
    }

    // Subtle top sheen
    let sheenRect = NSRect(
        x: iconRect.minX,
        y: iconRect.minY + iconRect.height * 0.45,
        width: iconRect.width,
        height: iconRect.height * 0.55
    )
    if let sheen = NSGradient(
        starting: NSColor.white.withAlphaComponent(0.0),
        ending: NSColor.white.withAlphaComponent(0.16)
    ) {
        sheen.draw(in: sheenRect, angle: 90.0)
    }

    // Main music note
    drawSymbol(
        named: "music.note",
        pointSize: s * 0.38,
        weight: .bold,
        color: .white,
        centeredAt: NSPoint(x: s * 0.50, y: s * 0.57)
    )

    // Subtle media transport row underneath (only clear at >= 32px)
    if px >= 32 {
        let transportColor = NSColor.white.withAlphaComponent(0.86)
        let transportY = s * 0.255
        let transportSize = s * 0.11
        drawSymbol(
            named: "backward.fill",
            pointSize: transportSize,
            weight: .semibold,
            color: transportColor,
            centeredAt: NSPoint(x: s * 0.31, y: transportY)
        )
        drawSymbol(
            named: "play.fill",
            pointSize: transportSize * 1.08,
            weight: .semibold,
            color: .white,
            centeredAt: NSPoint(x: s * 0.50, y: transportY)
        )
        drawSymbol(
            named: "forward.fill",
            pointSize: transportSize,
            weight: .semibold,
            color: transportColor,
            centeredAt: NSPoint(x: s * 0.69, y: transportY)
        )
    }

    cg.restoreGState()

    // Crisp subtle inner border
    NSColor.white.withAlphaComponent(0.18).setStroke()
    squircle.lineWidth = max(1.0, s * 0.008)
    squircle.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

var chunks = Data()
for entry in entries {
    guard let pngData = renderIcon(px: entry.px) else {
        fputs("Failed to render icon at \(entry.px)px\n", stderr)
        exit(1)
    }
    chunks.append(contentsOf: entry.tag.utf8)
    var chunkLength = UInt32(8 + pngData.count).bigEndian
    withUnsafeBytes(of: &chunkLength) { chunks.append(contentsOf: $0) }
    chunks.append(pngData)
}

var icnsData = Data("icns".utf8)
var totalLength = UInt32(8 + chunks.count).bigEndian
withUnsafeBytes(of: &totalLength) { icnsData.append(contentsOf: $0) }
icnsData.append(chunks)

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try icnsData.write(to: outputURL, options: .atomic)
