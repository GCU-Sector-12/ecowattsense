// Draws the EcoWattSense app icon with AppKit and writes AppBundle/AppIcon.icns.
// Run from client/macos:  swift Scripts/make-icon.swift
// Needs no external tools: the leaf and the bolt are SF Symbols.
import AppKit

let iconsetPath = "AppBundle/AppIcon.iconset"
let icnsPath = "AppBundle/AppIcon.icns"

// Names and pixel sizes that iconutil expects. Each one is drawn at its own size.
let iconFiles: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

func hex(_ value: Int, alpha: CGFloat = 1) -> NSColor {
    let red = CGFloat((value >> 16) & 0xFF) / 255
    let green = CGFloat((value >> 8) & 0xFF) / 255
    let blue = CGFloat(value & 0xFF) / 255
    return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

// Project colours. Everything below is drawn on a 1024 x 1024 canvas.
let topGreen = hex(0x255E4D)
let darkGreen = hex(0x133931)
let leafGreen = hex(0x50B54E)

func symbol(_ name: String, color: NSColor) -> NSImage {
    let size = NSImage.SymbolConfiguration(pointSize: 400, weight: .semibold)
    let paint = NSImage.SymbolConfiguration(paletteColors: [color])
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil),
        let image = base.withSymbolConfiguration(size.applying(paint))
    else { fail("SF Symbol \(name) is not available") }
    return image
}

// Draws the symbol scaled to the given height, centred on a point.
func drawSymbol(_ image: NSImage, height: CGFloat, center: NSPoint) {
    let width = height * image.size.width / image.size.height
    let rect = NSRect(
        x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    image.draw(in: rect)
}

// Standard macOS grid: 824 px shape inside the 1024 px canvas, room left for the shadow.
func drawBody() {
    let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)

    // The shadow comes from a plain fill. The gradient is painted over it.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    shadow.shadowBlurRadius = 28
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
    shadow.set()
    darkGreen.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: topGreen, ending: darkGreen)?.draw(in: path, angle: -90)

    // A thin light rim keeps the dark edge visible on a dark Dock.
    let rim = NSBezierPath(
        roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
    rim.lineWidth = 4
    NSColor.white.withAlphaComponent(0.16).setStroke()
    rim.stroke()
}

// Points on a circle. A symbol drawn at each of them grows an even outline.
func ring(around center: NSPoint, radius: CGFloat) -> [NSPoint] {
    let steps = 16
    return (0..<steps).map { step in
        let angle = 2 * CGFloat.pi * CGFloat(step) / CGFloat(steps)
        return NSPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }
}

func drawLeafAndBolt(small: Bool) {
    drawSymbol(symbol("leaf.fill", color: leafGreen), height: 600, center: NSPoint(x: 512, y: 512))
    let boltCenter = NSPoint(x: 500, y: 520)
    let white = symbol("bolt.fill", color: .white)

    // At 32 px and below an outline only smudges the bolt. A bigger plain bolt reads better.
    if small {
        drawSymbol(white, height: 400, center: boltCenter)
        return
    }

    // A dark outline around the white bolt looks like a cut into the leaf.
    // It also hides the leaf vein behind the bolt, which would look messy.
    let outline = symbol("bolt.fill", color: darkGreen)
    ring(around: boltCenter, radius: 16).forEach { drawSymbol(outline, height: 330, center: $0) }
    drawSymbol(white, height: 330, center: boltCenter)
}

func render(pixels: Int) -> Data {
    guard
        let blank = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let rep = blank.retagging(with: .sRGB),
        let context = NSGraphicsContext(bitmapImageRep: rep)
    else { fail("cannot create a \(pixels) px bitmap") }

    // One point equals one pixel, so scale the 1024 canvas down to this size.
    let scale = CGFloat(pixels) / 1024
    context.imageInterpolation = .high
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: scale, y: scale)
    drawBody()
    drawLeafAndBolt(small: pixels <= 32)
    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:])
    else { fail("cannot encode PNG at \(pixels) px") }
    return png
}

func write(_ data: Data, to path: String) {
    do { try data.write(to: URL(fileURLWithPath: path)) } catch { fail("cannot write \(path): \(error)") }
}

func run(_ tool: String, _ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    do { try process.run() } catch { fail("cannot start \(tool): \(error)") }
    process.waitUntilExit()
    if process.terminationStatus != 0 { fail("\(tool) failed") }
}

func writeIconFile(_ file: (name: String, pixels: Int)) {
    write(render(pixels: file.pixels), to: "\(iconsetPath)/\(file.name).png")
}

guard FileManager.default.fileExists(atPath: "AppBundle") else {
    fail("run this from client/macos")
}

let fileManager = FileManager.default
try? fileManager.removeItem(atPath: iconsetPath)
do {
    try fileManager.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)
} catch { fail("cannot create \(iconsetPath): \(error)") }

iconFiles.forEach(writeIconFile)
run("/usr/bin/iconutil", ["-c", "icns", iconsetPath, "-o", icnsPath])
// Only the .icns is kept in git.
try? fileManager.removeItem(atPath: iconsetPath)
print("Wrote \(icnsPath)")
