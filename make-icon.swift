// Renders the 1024×1024 app icon from AppIcon-source.png (the Stay Awake icon from milsinery.com):
// `swift make-icon.swift icon-1024.png`
import AppKit

let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let sourceURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("AppIcon-source.png")
guard let source = NSImage(contentsOf: sourceURL) else {
    FileHandle.standardError.write(Data("AppIcon-source.png not found at \(sourceURL.path)\n".utf8))
    exit(1)
}

// Apple's macOS icon grid: an 824 pt body with a 100 pt margin.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.shadowBlurRadius = 28
shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
shadow.set()
NSColor.white.setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// The site artwork is a full square; fit it into the rounded body.
NSGraphicsContext.saveGraphicsState()
shape.addClip()
NSGraphicsContext.current?.imageInterpolation = .high
source.draw(in: body, from: .zero, operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
