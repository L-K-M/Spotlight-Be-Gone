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

// This compact cut uses broader strokes than the field patch so the legs and
// long feelers remain distinct inside the Finder and Dock magnifying glass.
func drawCockroach() {
    let mahogany = NSColor(srgbRed: 0.39, green: 0.14, blue: 0.09, alpha: 1)
    let chestnut = NSColor(srgbRed: 0.68, green: 0.26, blue: 0.13, alpha: 1)
    let copper = NSColor(srgbRed: 0.88, green: 0.45, blue: 0.23, alpha: 1)
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func printShape(_ path: NSBezierPath, _ fill: NSColor, _ outline: CGFloat) {
        fill.setFill()
        path.fill()
        ink.setStroke()
        path.lineWidth = outline
        path.lineJoinStyle = .round
        path.stroke()
    }
    for side: CGFloat in [-1, 1] {
        func leg(_ points: [(CGFloat, CGFloat)], _ width: CGFloat) {
            stroke(points.map { point($0.0, side * $0.1) }, width: width, color: ink)
        }
        leg([(10, 5), (17, 12), (25, 14), (28, 17)], 2.4)
        leg([(3, 6), (2, 16), (-9, 22), (-12, 22)], 2.6)
        leg([(-8, 6), (-13, 15), (-29, 18), (-34, 21)], 2.8)
        for (x, y) in [(22.0, 13.2), (-3.0, 18.6), (-18.0, 15.9), (-24.0, 17.0)] {
            leg([(x, y), (x - 1.5, y + 3)], 1.1)
        }
    }

    let antennae = NSBezierPath()
    antennae.move(to: point(19, -2))
    antennae.curve(to: point(52, -6), controlPoint1: point(32, -20), controlPoint2: point(48, -14))
    antennae.move(to: point(20, 2))
    antennae.curve(to: point(53, 18), controlPoint1: point(38, -1), controlPoint2: point(51, 8))
    antennae.lineWidth = 1.7
    antennae.lineCapStyle = .round
    ink.setStroke()
    antennae.stroke()

    let head = NSBezierPath(ovalIn: CGRect(x: 11.5, y: -5.9, width: 14, height: 11.8))
    printShape(head, mahogany, 1.8)
    ink.setFill()
    NSBezierPath(ovalIn: CGRect(x: 20.3, y: 1.7, width: 3.6, height: 2.7)).fill()

    let back = NSBezierPath()
    back.move(to: point(12, -7.5))
    back.curve(to: point(-30, -4.5), controlPoint1: point(4, -14), controlPoint2: point(-21, -11))
    back.curve(to: point(-31.3, 4.6), controlPoint1: point(-36, -0.8), controlPoint2: point(-35, 2.2))
    back.curve(to: point(11, 8.2), controlPoint1: point(-19, 12), controlPoint2: point(4, 12.3))
    back.close()
    printShape(back, chestnut, 2.4)

    let lowerWing = NSBezierPath()
    lowerWing.move(to: point(10, -1.4))
    lowerWing.curve(to: point(-31.1, 3.4), controlPoint1: point(-6, -2), controlPoint2: point(-19, 3.2))
    lowerWing.curve(to: point(11, 8.2), controlPoint1: point(-21, 11.8), controlPoint2: point(2, 12.5))
    lowerWing.close()
    printShape(lowerWing, mahogany, 1.3)
    stroke([point(3.8, -6.6), point(-8, -6.6), point(-21, -3.8)], width: 1.6, color: copper)
    stroke([point(4.1, 4.2), point(-7.5, 4.8), point(-20, 6)], width: 1.4, color: copper)

    let shield = NSBezierPath()
    shield.move(to: point(5.1, -8.8))
    shield.curve(to: point(18.4, -3.9), controlPoint1: point(11, -12), controlPoint2: point(17, -8.7))
    shield.curve(to: point(9.1, 9.2), controlPoint1: point(23.3, 3.2), controlPoint2: point(16, 10))
    shield.curve(to: point(5.1, -8.8), controlPoint1: point(8, 1), controlPoint2: point(7.2, -4))
    shield.close()
    printShape(shield, copper, 1.9)
    mahogany.setFill()
    NSBezierPath(ovalIn: CGRect(x: 8.8, y: -6.8, width: 8.4, height: 12.8)).fill()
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

    let handle = [CGPoint(x: 631, y: 409), CGPoint(x: 783, y: 257)]
    stroke(handle, width: 104, color: ink)
    stroke([CGPoint(x: 673, y: 367), CGPoint(x: 783, y: 257)], width: 57, color: scarlet)
    let lens = NSBezierPath(ovalIn: CGRect(x: 191, y: 289, width: 566, height: 566))
    ink.setFill()
    lens.fill()
    paper.setFill()
    NSBezierPath(ovalIn: CGRect(x: 224, y: 322, width: 500, height: 500)).fill()

    context.cgContext.saveGState()
    context.cgContext.translateBy(x: 439, y: 554)
    context.cgContext.rotate(by: 31 * .pi / 180)
    context.cgContext.scaleBy(x: 4.98, y: -4.98)
    drawCockroach()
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
