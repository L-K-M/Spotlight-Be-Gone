// Generates a macOS iconset using AppKit. Pass the destination .iconset directory.
import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Expected an output .iconset directory")
}
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

let ink = NSColor(srgbRed: 23 / 255, green: 53 / 255, blue: 45 / 255, alpha: 1)
let marigold = NSColor(srgbRed: 243 / 255, green: 196 / 255, blue: 82 / 255, alpha: 1)
let scarlet = NSColor(srgbRed: 207 / 255, green: 77 / 255, blue: 49 / 255, alpha: 1)
let paper = NSColor(srgbRed: 1, green: 245 / 255, blue: 221 / 255, alpha: 1)

func stroke(_ points: [CGPoint], width: CGFloat, color: NSColor) {
    let path = NSBezierPath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.line(to: point) }
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
}

func drawBeetle() {
    ink.setFill()
    // Mirror three separate jointed legs and two short antennae around the wing seam.
    for side: CGFloat in [-1, 1] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: side * x, y: y) }
        stroke([point(58, 45), point(109, 66), point(135, 97)], width: 19, color: ink)
        stroke([point(68, 3), point(124, 5), point(145, 20)], width: 19, color: ink)
        stroke([point(62, -43), point(108, -63), point(132, -106)], width: 19, color: ink)
        stroke([point(18, 95), point(37, 130), point(53, 141)], width: 13, color: ink)
    }

    NSBezierPath(ovalIn: CGRect(x: -38, y: 65, width: 76, height: 54)).fill()
    let thorax = NSBezierPath()
    thorax.move(to: CGPoint(x: -65, y: 53))
    thorax.curve(to: CGPoint(x: 0, y: 92), controlPoint1: CGPoint(x: -59, y: 85), controlPoint2: CGPoint(x: -39, y: 92))
    thorax.curve(to: CGPoint(x: 65, y: 53), controlPoint1: CGPoint(x: 39, y: 92), controlPoint2: CGPoint(x: 59, y: 85))
    thorax.close()
    thorax.fill()

    // Each wing cover has a rounded shoulder and a tapered tip, divided by a paper seam.
    for side: CGFloat in [-1, 1] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: side * x, y: y) }
        let wing = NSBezierPath()
        wing.move(to: point(6, 44))
        wing.curve(to: point(72, 42), controlPoint1: point(30, 48), controlPoint2: point(59, 48))
        wing.curve(to: point(77, -57), controlPoint1: point(92, 13), controlPoint2: point(89, -25))
        wing.curve(to: point(5, -122), controlPoint1: point(62, -96), controlPoint2: point(34, -117))
        wing.close()
        ink.setFill()
        wing.fill()
        stroke([point(50, 19), point(54, 2), point(53, -12)], width: 10, color: marigold)
    }
}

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

    let base = NSBezierPath(roundedRect: CGRect(x: 91, y: 91, width: 842, height: 842),
                            xRadius: 186, yRadius: 186)
    ink.setFill()
    base.fill()
    let plate = NSBezierPath(roundedRect: CGRect(x: 122, y: 130, width: 780, height: 772),
                             xRadius: 158, yRadius: 158)
    marigold.setFill()
    plate.fill()

    let handle = [CGPoint(x: 590, y: 438), CGPoint(x: 750, y: 278)]
    stroke(handle, width: 104, color: ink)
    stroke([CGPoint(x: 649, y: 379), CGPoint(x: 750, y: 278)], width: 57, color: scarlet)
    let lens = NSBezierPath(ovalIn: CGRect(x: 210, y: 306, width: 514, height: 514))
    ink.setFill()
    lens.fill()
    paper.setFill()
    NSBezierPath(ovalIn: CGRect(x: 243, y: 339, width: 448, height: 448)).fill()

    context.cgContext.saveGState()
    context.cgContext.translateBy(x: 467, y: 555)
    context.cgContext.rotate(by: -9 * .pi / 180)
    context.cgContext.scaleBy(x: 1.14, y: 1.14)
    drawBeetle()
    context.cgContext.restoreGState()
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
