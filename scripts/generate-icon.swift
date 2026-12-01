// Generates a macOS iconset using AppKit. Pass the destination .iconset directory.
import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Expected an output .iconset directory")
}
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    context.cgContext.setShouldAntialias(true)

    let base = NSBezierPath(roundedRect: NSRect(x: 91, y: 91, width: 842, height: 842),
                            xRadius: 195, yRadius: 195)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.32)
    shadow.shadowBlurRadius = 18 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -9 * scale)
    shadow.set()
    NSColor(srgbRed: 0.04, green: 0.15, blue: 0.14, alpha: 1).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    let upper = NSColor(srgbRed: 0.11, green: 0.29, blue: 0.24, alpha: 1)
    let lower = NSColor(srgbRed: 0.035, green: 0.12, blue: 0.115, alpha: 1)
    NSGradient(starting: upper, ending: lower)?.draw(in: base, angle: -75)

    let mint = NSColor(srgbRed: 0.62, green: 0.96, blue: 0.78, alpha: 1)
    mint.setStroke()
    let mark = NSBezierPath()
    mark.lineWidth = 57
    mark.lineCapStyle = .round
    mark.appendArc(withCenter: NSPoint(x: 475, y: 550), radius: 170,
                   startAngle: 121, endAngle: 419, clockwise: false)
    mark.move(to: NSPoint(x: 475, y: 748))
    mark.line(to: NSPoint(x: 475, y: 626))
    mark.move(to: NSPoint(x: 596, y: 429))
    mark.line(to: NSPoint(x: 728, y: 297))
    mark.stroke()
    context.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let suffix = density == 1 ? "" : "@2x"
        let name = "icon_\(size)x\(size)\(suffix).png"
        try render(pixels: size * density).write(to: destination.appendingPathComponent(name))
    }
}
