import SwiftUI

/// A screen-printed field patch, drawn in a 144 × 76 point design space.
struct PestBadge: View {
    private let ink = Color(red: 0.13, green: 0.14, blue: 0.12)
    private let paper = Color(red: 1.00, green: 0.94, blue: 0.77)
    private let gold = Color(red: 0.99, green: 0.70, blue: 0.13)
    private let red = Color(red: 0.78, green: 0.22, blue: 0.12)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 144, size.height / 76)
            context.translateBy(x: (size.width - 144 * scale) / 2, y: (size.height - 76 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            drawPatch(in: context)
            drawBug(in: context)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawPatch(in context: GraphicsContext) {
        let rim = polygon([(2, 24), (20, 9), (113, 4), (139, 20),
                           (137, 49), (118, 66), (27, 72), (5, 59)])
        let offset = CGAffineTransform(translationX: 2, y: 2)
        context.fill(rim.applying(offset), with: .color(ink))
        printShape(rim, fill: gold, width: 2.1, in: context)
        let field = polygon([(7, 26), (22, 14), (112, 9), (133, 23),
                             (132, 47), (116, 61), (28, 67), (10, 56)])
        printShape(field, fill: paper, width: 1.1, in: context)

        // Broken registration ring leaves room around the silhouette and antennae.
        let center = CGPoint(x: 75, y: 37)
        for (start, end) in [(8.0, 70.0), (98.0, 168.0), (190.0, 245.0), (274.0, 346.0)] {
            var arc = Path()
            arc.addArc(center: center, radius: 24, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
            context.stroke(arc, with: .color(red), lineWidth: 1.35)
        }
        let ticks: [[(CGFloat, CGFloat)]] = [[(45, 37), (54, 37)], [(96, 37), (106, 37)],
                                             [(75, 10), (75, 16)], [(75, 58), (75, 64)]]
        for line in ticks {
            stroke(line, color: red, width: 1.4, in: context)
        }

        // Short engraved rules flank the sight, like the wings of a service patch.
        for (x, y, length) in [(17.0, 33.0, 14.0), (15, 38, 22), (17, 43, 12),
                               (116, 30, 9), (110, 35, 18), (117, 40, 8)] {
            stroke([(x, y), (x + length, y - 0.9)], color: ink, width: 1.4, in: context)
        }
    }

    private func drawBug(in context: GraphicsContext) {
        // Six bent legs and two quivering feelers are printed behind the body.
        let legs: [[(CGFloat, CGFloat)]] = [
            [(63, 40), (54, 41), (47, 47), (44, 46)],
            [(71, 42), (63, 49), (54, 52), (51, 51)],
            [(82, 40), (89, 46), (96, 45), (98, 43)],
            [(64, 45), (60, 52), (50, 57), (45, 56)],
            [(74, 46), (73, 55), (65, 60), (60, 60)],
            [(82, 45), (87, 53), (95, 52), (98, 49)]
        ]
        for leg in legs { stroke(leg, color: ink, width: 2.4, in: context) }
        stroke([(81, 32), (81, 24), (77, 20)], color: ink, width: 2.3, in: context)
        stroke([(86, 31), (90, 22), (96, 18)], color: ink, width: 2.3, in: context)
        ellipse(74.5, 17.5, 4.9, 4, fill: red, width: 1.2, in: context)
        ellipse(94, 15, 5.3, 4.5, fill: red, width: 1.2, in: context)

        // Two swept wings with hand-cut vein lines.
        let farWing = Path { p in
            p.move(to: CGPoint(x: 75, y: 37))
            p.addQuadCurve(to: CGPoint(x: 63, y: 15), control: CGPoint(x: 74, y: 18))
            p.addQuadCurve(to: CGPoint(x: 61, y: 25), control: CGPoint(x: 54, y: 10))
            p.addQuadCurve(to: CGPoint(x: 75, y: 37), control: CGPoint(x: 65, y: 32))
        }
        printShape(farWing, fill: gold, width: 2.1, in: context)
        let nearWing = Path { p in
            p.move(to: CGPoint(x: 74, y: 38))
            p.addQuadCurve(to: CGPoint(x: 43, y: 19), control: CGPoint(x: 58, y: 13))
            p.addQuadCurve(to: CGPoint(x: 47, y: 30), control: CGPoint(x: 36, y: 23))
            p.addQuadCurve(to: CGPoint(x: 74, y: 38), control: CGPoint(x: 57, y: 36))
        }
        printShape(nearWing, fill: paper, width: 2.2, in: context)
        stroke([(46, 23), (55, 26), (69, 35)], color: ink, width: 1.3, in: context)
        stroke([(55, 26), (54, 22)], color: ink, width: 1, in: context)

        let abdomen = Path { p in
            p.move(to: CGPoint(x: 45, y: 39))
            p.addQuadCurve(to: CGPoint(x: 69, y: 34), control: CGPoint(x: 59, y: 28))
            p.addQuadCurve(to: CGPoint(x: 72, y: 46), control: CGPoint(x: 77, y: 35))
            p.addQuadCurve(to: CGPoint(x: 45, y: 39), control: CGPoint(x: 58, y: 57))
        }
        printShape(abdomen, fill: gold, width: 2.1, in: context)
        var stripes = context
        stripes.clip(to: abdomen)
        for x: CGFloat in [53, 63] {
            stroke([(x + 4, 32), (x, 41), (x, 50)], color: ink, width: 4.0, in: stripes)
        }
        ellipse(68, 33, 15, 16, fill: ink, width: 1, in: context)
        ellipse(77, 29, 18, 18, fill: gold, width: 2.2, in: context)

        // Slanted brows and forward-looking pupils give the pest its expression.
        ellipse(83, 28.5, 8, 10.5, fill: paper, width: 1.5, in: context)
        ellipse(90, 29.5, 7.2, 9, fill: paper, width: 1.5, in: context)
        ellipse(87.1, 32.8, 2.8, 4.1, fill: ink, width: 0, in: context)
        ellipse(93.8, 32.5, 2.6, 3.8, fill: ink, width: 0, in: context)
        stroke([(82, 28), (89.7, 31.5)], color: ink, width: 2.3, in: context)
        stroke([(91, 31.2), (97, 27.8)], color: ink, width: 2.2, in: context)
        stroke([(85.5, 42.2), (89, 40.7), (92, 41.4)], color: ink, width: 1.5, in: context)
    }

    private func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = polyline(points)
        path.closeSubpath()
        return path
    }

    private func polyline(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: CGPoint(x: first.0, y: first.1))
        for (x, y) in points.dropFirst() { path.addLine(to: CGPoint(x: x, y: y)) }
        return path
    }

    private func stroke(_ points: [(CGFloat, CGFloat)], color: Color, width: CGFloat, in context: GraphicsContext) {
        context.stroke(polyline(points), with: .color(color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func printShape(_ path: Path, fill: Color, width: CGFloat, in context: GraphicsContext) {
        context.fill(path, with: .color(fill))
        if width > 0 {
            context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
    }

    private func ellipse(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                         fill: Color, width lineWidth: CGFloat, in context: GraphicsContext) {
        let path = Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height))
        printShape(path, fill: fill, width: lineWidth, in: context)
    }
}
