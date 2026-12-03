import SpotlightCore
import SwiftUI

/// How the badge's cockroach reacts to Spotlight.
enum PestMood: Equatable {
    /// The indexer is using CPU. `intensity` (0...1) sets the pace.
    case scurrying(intensity: Double)
    /// The indexer is quiet.
    case resting
    /// No visible volume has indexing on.
    case gone

    /// Smooths the last few samples so the mood does not flip on every reading.
    static func from(recentIndexerCPU: [Double], volumes: [Volume]?) -> PestMood {
        if let volumes, !volumes.isEmpty,
           volumes.allSatisfy({ $0.indexing == .disabled || $0.indexing == .searchDisabled }) {
            return .gone
        }
        guard !recentIndexerCPU.isEmpty else { return .resting }
        let average = recentIndexerCPU.reduce(0, +) / Double(recentIndexerCPU.count)
        return average >= 5 ? .scurrying(intensity: min(average / 100, 1)) : .resting
    }
}

/// A screen-printed field patch, drawn in a 144 × 76 point design space.
struct PestBadge: View {
    var mood: PestMood = .resting
    /// Changes with each CPU sample. A scurrying bug runs for a moment after each one.
    var pulse: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var running = false

    private let ink = Color(red: 0.13, green: 0.14, blue: 0.12)
    private let paper = Color(red: 1.00, green: 0.94, blue: 0.77)
    private let gold = Color(red: 0.99, green: 0.70, blue: 0.13)
    private let red = Color(red: 0.78, green: 0.22, blue: 0.12)

    // A CPU monitor must not spend noticeable CPU on its mascot. The bug runs in
    // short stop-motion bursts after each busy sample: continuous 15 fps drawing
    // measured about 2.4% of a core in a release build.
    private var animates: Bool {
        if case .scurrying = mood { return !reduceMotion && running }
        return false
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !animates)) { timeline in
            let time = animates ? timeline.date.timeIntervalSinceReferenceDate : 0
            Canvas { context, size in
                let scale = min(size.width / 144, size.height / 76)
                context.translateBy(x: (size.width - 144 * scale) / 2, y: (size.height - 76 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                drawPatch(in: context)
                switch mood {
                case .gone:
                    drawDefeatedBug(in: context)
                    drawStamp(in: context)
                case .resting:
                    drawCockroach(in: context, phase: 0, stride: 0)
                case .scurrying(let intensity):
                    // 1.2 to 3 strides a second, faster with more indexer CPU.
                    let phase = time * 2 * .pi * (1.2 + 1.8 * intensity)
                    drawCockroach(in: context, phase: phase, stride: reduceMotion ? 0 : 0.2)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: pulse) {
            guard case .scurrying = mood, !reduceMotion, pulse != nil else {
                running = false
                return
            }
            running = true
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { running = false }
        }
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
        for (x, y, length) in [(16.0, 34.0, 10.0), (14, 39, 14), (16, 44, 8),
                               (115, 46, 9), (110, 50, 15), (113, 54, 8)] {
            stroke([(x, y), (x + length, y - 0.9)], color: ink, width: 1.4, in: context)
        }
    }

    private var mahogany: Color { Color(red: 0.43, green: 0.16, blue: 0.11) }
    private var chestnut: Color { Color(red: 0.69, green: 0.28, blue: 0.14) }
    private var copper: Color { Color(red: 0.86, green: 0.46, blue: 0.24) }

    /// `phase` drives the gait in radians; `stride` is each leg's swing in radians.
    private func drawCockroach(in context: GraphicsContext, phase: Double, stride: Double) {
        var bug = context
        // A scurrying bug shuffles slightly along its body axis.
        bug.translateBy(x: 72 + 0.7 * sin(phase * 2) * (stride > 0 ? 1 : 0), y: 38)
        bug.rotate(by: .degrees(-14))

        // Splayed tibiae carry the outward-facing spines of a running cockroach.
        // Each leg swings around its root; a tripod gait pairs front and hind legs
        // on one side with the middle leg on the other.
        let legs: [(points: [(CGFloat, CGFloat)], width: CGFloat, spines: [(CGFloat, CGFloat)])] = [
            ([(12, 5), (19, 11), (27, 13), (30, 16)], 1.8, [(25, 12.5), (21.5, 11.8)]),
            ([(4, 6), (4, 15), (-7, 21), (-11, 21)], 2.0, [(0, 17.1), (-4, 19.4)]),
            ([(-8, 6), (-13, 14), (-31, 16.5), (-36, 16.8)], 2.2, [(-19, 15), (-24, 15.9), (-28, 16.2)])
        ]
        for (sideIndex, side) in [CGFloat(-1), 1].enumerated() {
            for (legIndex, leg) in legs.enumerated() {
                let swing = stride * sin(phase + ((legIndex + sideIndex) % 2 == 0 ? 0 : .pi))
                let root = leg.points[0]
                func place(_ point: (CGFloat, CGFloat)) -> (CGFloat, CGFloat) {
                    let turned = rotate(point, around: root, by: swing)
                    return (turned.0, turned.1 * side)
                }
                stroke(leg.points.map(place), color: ink, width: leg.width, in: bug)
                for (x, y) in leg.spines {
                    stroke([place((x, y)), place((x - 0.9, y + 2.8))], color: ink, width: 0.9, in: bug)
                }
            }
        }

        // Two long antennae sweep out from the partly hooded head and twitch in turn.
        func feeler(_ points: [(CGFloat, CGFloat)], twitch: Double) {
            let placed = points.map { rotate($0, around: points[0], by: twitch) }
            let path = Path { p in
                p.move(to: CGPoint(x: placed[0].0, y: placed[0].1))
                p.addCurve(to: CGPoint(x: placed[3].0, y: placed[3].1),
                           control1: CGPoint(x: placed[1].0, y: placed[1].1),
                           control2: CGPoint(x: placed[2].0, y: placed[2].1))
            }
            bug.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
        let twitch = stride * 0.5 * sin(phase * 1.7)
        feeler([(21, -2), (34, -16), (46, -13), (53, -4)], twitch: twitch)
        feeler([(23, 2), (43, -2), (50, 6), (55, 15)], twitch: -twitch)
        ellipse(13, -5.2, 13, 10.4, fill: mahogany, width: 1.7, in: bug)
        ellipse(21.4, -4.4, 3.1, 2.3, fill: ink, width: 0, in: bug)
        ellipse(21.7, 1.5, 3.1, 2.5, fill: ink, width: 0, in: bug)
        ellipse(23.0, 1.8, 1.0, 0.8, fill: paper, width: 0, in: bug)

        // Broader at the shoulders, the leathery forewings overlap to the rounded tail.
        let abdomen = Path { p in
            p.move(to: CGPoint(x: 13, y: -6))
            p.addQuadCurve(to: CGPoint(x: -14, y: -9), control: CGPoint(x: 1, y: -12))
            p.addQuadCurve(to: CGPoint(x: -33, y: -2), control: CGPoint(x: -27, y: -7))
            p.addQuadCurve(to: CGPoint(x: -32, y: 4), control: CGPoint(x: -36, y: 1))
            p.addQuadCurve(to: CGPoint(x: -7, y: 10), control: CGPoint(x: -23, y: 10))
            p.addQuadCurve(to: CGPoint(x: 13, y: 6), control: CGPoint(x: 7, y: 12))
            p.closeSubpath()
        }
        printShape(abdomen, fill: mahogany, width: 1.9, in: bug)
        let upperWing = Path { p in
            p.move(to: CGPoint(x: 11, y: -6))
            p.addQuadCurve(to: CGPoint(x: -14, y: -8.4), control: CGPoint(x: 1, y: -11.5))
            p.addQuadCurve(to: CGPoint(x: -32, y: -0.5), control: CGPoint(x: -27, y: -6))
            p.addQuadCurve(to: CGPoint(x: -16, y: 1.1), control: CGPoint(x: -28, y: 1.7))
            p.addQuadCurve(to: CGPoint(x: 10, y: 3), control: CGPoint(x: 1, y: -0.3))
            p.closeSubpath()
        }
        printShape(upperWing, fill: chestnut, width: 1.1, in: bug)
        let nearWing = Path { p in
            p.move(to: CGPoint(x: 12, y: -0.6))
            p.addQuadCurve(to: CGPoint(x: -14, y: 1.6), control: CGPoint(x: 1, y: -1.6))
            p.addQuadCurve(to: CGPoint(x: -32, y: 3.7), control: CGPoint(x: -26, y: 3.4))
            p.addQuadCurve(to: CGPoint(x: -10, y: 9.2), control: CGPoint(x: -24, y: 9.3))
            p.addQuadCurve(to: CGPoint(x: 11, y: 6.7), control: CGPoint(x: 4, y: 10.7))
            p.closeSubpath()
        }
        printShape(nearWing, fill: chestnut, width: 1.2, in: bug)
        stroke([(4, -5.8), (-9, -6.0), (-22, -3.9)], color: copper, width: 1.5, in: bug)
        stroke([(5, -3.7), (-11, -2.5), (-24, -0.5)], color: mahogany, width: 0.75, in: bug)
        stroke([(5, 4.1), (-10, 4.2), (-23, 5.6)], color: copper, width: 1.2, in: bug)
        stroke([(3, 6.1), (-9, 7.0), (-17, 7.0)], color: mahogany, width: 0.8, in: bug)

        // The rounded pronotum sits over both wing roots and much of the head.
        let shield = Path { p in
            p.move(to: CGPoint(x: 5.4, y: -8.1))
            p.addQuadCurve(to: CGPoint(x: 16, y: -7.1), control: CGPoint(x: 11, y: -10.3))
            p.addQuadCurve(to: CGPoint(x: 19.1, y: 3), control: CGPoint(x: 21, y: -4))
            p.addQuadCurve(to: CGPoint(x: 9, y: 8.8), control: CGPoint(x: 17, y: 8.8))
            p.addQuadCurve(to: CGPoint(x: 6.7, y: 5.8), control: CGPoint(x: 7, y: 9))
            p.addQuadCurve(to: CGPoint(x: 5.4, y: -8.1), control: CGPoint(x: 9, y: -1))
            p.closeSubpath()
        }
        printShape(shield, fill: copper, width: 1.7, in: bug)
        ellipse(8.4, -5.9, 8.8, 11.7, fill: mahogany, width: 0, in: bug)
        stroke([(12, -5.1), (15, -4), (16.1, -2.4)], color: chestnut, width: 1.1, in: bug)
    }

    /// Belly up with its legs in the air: what is left once indexing is off everywhere.
    private func drawDefeatedBug(in context: GraphicsContext) {
        var bug = context
        bug.translateBy(x: 70, y: 46)
        bug.rotate(by: .degrees(-6))

        // Bent legs point up from the belly, each ending in a small hooked foot.
        let legs: [(x: CGFloat, lean: CGFloat)] = [(-15, -4), (-8, -1.5), (-1, 1), (6, 3), (12, 5), (17, 7)]
        for (x, lean) in legs {
            let knee: (CGFloat, CGFloat) = (x + lean * 0.4, -16)
            let foot: (CGFloat, CGFloat) = (x + lean, -24)
            stroke([(x, -6), knee, foot, (foot.0 + 2.4, foot.1 + 1.2)], color: ink, width: 1.7, in: bug)
        }

        // The body seen from the side: a rounded shell with belly segments and a tail.
        stroke([(-24, 1), (-31, -3)], color: ink, width: 1.3, in: bug)
        stroke([(-24, 3), (-31, 5)], color: ink, width: 1.3, in: bug)
        let body = Path(ellipseIn: CGRect(x: -25, y: -8, width: 48, height: 17))
        printShape(body, fill: mahogany, width: 1.7, in: bug)
        for x: CGFloat in [-13, -5, 3, 11] {
            let segment = Path { p in
                p.move(to: CGPoint(x: x, y: -7))
                p.addQuadCurve(to: CGPoint(x: x, y: 8), control: CGPoint(x: x + 3, y: 0.5))
            }
            bug.stroke(segment, with: .color(copper), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }

        // Head with crossed-out eye; the antennae droop to the ground.
        ellipse(20, -6, 13, 12, fill: chestnut, width: 1.6, in: bug)
        stroke([(25, -3), (29, 1)], color: paper, width: 1.3, in: bug)
        stroke([(29, -3), (25, 1)], color: paper, width: 1.3, in: bug)
        let droop = Path { p in
            p.move(to: CGPoint(x: 31, y: 2))
            p.addQuadCurve(to: CGPoint(x: 44, y: 13), control: CGPoint(x: 41, y: 1))
            p.move(to: CGPoint(x: 30, y: 4))
            p.addQuadCurve(to: CGPoint(x: 38, y: 16), control: CGPoint(x: 37, y: 6))
        }
        bug.stroke(droop, with: .color(ink), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }

    /// A rubber stamp across the patch.
    private func drawStamp(in context: GraphicsContext) {
        var stamp = context
        stamp.translateBy(x: 104, y: 22)
        stamp.rotate(by: .degrees(-11))
        let frame = CGRect(x: -27, y: -8, width: 54, height: 16)
        stamp.fill(Path(roundedRect: frame, cornerRadius: 3), with: .color(paper.opacity(0.75)))
        stamp.stroke(Path(roundedRect: frame, cornerRadius: 3), with: .color(red), lineWidth: 1.6)
        stamp.stroke(Path(roundedRect: frame.insetBy(dx: 2.2, dy: 2.2), cornerRadius: 2), with: .color(red), lineWidth: 0.6)
        stamp.draw(Text("BE GONE").font(.system(size: 8.5, weight: .black, design: .monospaced)).foregroundStyle(red),
                   at: .zero, anchor: .center)
    }

    private func rotate(_ point: (CGFloat, CGFloat), around origin: (CGFloat, CGFloat), by angle: Double) -> (CGFloat, CGFloat) {
        guard angle != 0 else { return point }
        let dx = point.0 - origin.0, dy = point.1 - origin.1
        let c = CGFloat(cos(angle)), s = CGFloat(sin(angle))
        return (origin.0 + dx * c - dy * s, origin.1 + dx * s + dy * c)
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
