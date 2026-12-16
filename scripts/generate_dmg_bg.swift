import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_dmg_bg.swift <output-png-path>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let width = 560
let height = 360

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    NSGraphicsContext.restoreGraphicsState()
    exit(1)
}
NSGraphicsContext.current = ctx
let cg = ctx.cgContext
cg.setAllowsAntialiasing(true)
cg.setShouldAntialias(true)
cg.interpolationQuality = .high

let bounds = NSRect(x: 0, y: 0, width: width, height: height)
let topColor = NSColor(srgbRed: 247.0 / 255.0, green: 248.0 / 255.0, blue: 250.0 / 255.0, alpha: 1.0)
let bottomColor = NSColor(srgbRed: 236.0 / 255.0, green: 238.0 / 255.0, blue: 242.0 / 255.0, alpha: 1.0)
if let gradient = NSGradient(starting: bottomColor, ending: topColor) {
    gradient.draw(in: bounds, angle: 90.0)
}

// Language-neutral arrow centered between app icon (x=145, y=170) and Applications (x=415, y=170).
// AppKit origin is bottom-left, so Finder y=170 corresponds to y = 360 - 170 = 190.
let arrowColor = NSColor(srgbRed: 142.0 / 255.0, green: 147.0 / 255.0, blue: 156.0 / 255.0, alpha: 0.85)
let config = NSImage.SymbolConfiguration(pointSize: 34, weight: .medium)
    .applying(.init(paletteColors: [arrowColor]))
if let arrow = NSImage(systemSymbolName: "arrow.right", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let sz = arrow.size
    let rect = NSRect(
        x: CGFloat(width) / 2.0 - sz.width / 2.0,
        y: (CGFloat(height) - 170.0) - sz.height / 2.0,
        width: sz.width,
        height: sz.height
    )
    arrow.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
}

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try pngData.write(to: outputURL, options: .atomic)
