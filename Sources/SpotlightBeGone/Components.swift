import SpotlightCore
import SwiftUI

extension Color {
    static let evergreen = Color(red: 0.090, green: 0.208, blue: 0.176)
    static let marigold = Color(red: 0.953, green: 0.769, blue: 0.322)
    static let fieldPaper = Color(red: 1, green: 0.961, blue: 0.867)
    static let leaf = adaptive(light: 0x306147, dark: 0xC1DDA7)
    static let fieldGround = adaptive(light: 0xF4EFDf, dark: 0x1C2925)
    static let cardFill = adaptive(light: 0xFFFCF3, dark: 0x283830)
    static let fieldRule = adaptive(light: 0xCECAB4, dark: 0x4F6154)
    /// Gold that keeps its contrast on cream cards (light) and dark cards (dark).
    static let ochre = adaptive(light: 0xC8901A, dark: 0xF3C452)
    // The mascot header is printed on cream in light mode and on dark field
    // paper in dark mode, so it does not glare in an otherwise dark window.
    static let patchPaper = adaptive(light: 0xFFF5DD, dark: 0x2B3A31)
    static let patchInk = adaptive(light: 0x17352D, dark: 0xFFF5DD)
    // Lighter than system red so it stays legible on the dark button bezel.
    static let destructive = adaptive(light: 0xFF3B30, dark: 0xFF6B5C)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

// Printed diagonal rule used on the service patch and the instrument panel.
struct FieldStripe: View {
    var body: some View {
        Canvas { context, size in
            for x in stride(from: -12.0, to: size.width + 12, by: 14) {
                var mark = Path()
                mark.move(to: CGPoint(x: x, y: size.height))
                mark.addLine(to: CGPoint(x: x + 5, y: 0))
                mark.addLine(to: CGPoint(x: x + 11, y: 0))
                mark.addLine(to: CGPoint(x: x + 6, y: size.height))
                mark.closeSubpath()
                context.fill(mark, with: .color(.marigold))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

struct PageHeader: View {
    let symbol: String
    let title: String
    let subtitle: String
    var showsMascot = false
    var pestLevel: PestLevel?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    if !showsMascot {
                        Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.evergreen).frame(width: 33, height: 33)
                            .background(Color.marigold, in: RoundedRectangle(cornerRadius: 8))
                    }
                    Text(title).font(.system(size: showsMascot ? 37 : 30, weight: .heavy, design: .serif))
                        .tracking(-1).fixedSize(horizontal: false, vertical: true)
                }
                Text(subtitle).font(.callout)
                    .foregroundStyle(showsMascot ? Color.patchInk.opacity(0.84) : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if showsMascot {
                Spacer(minLength: 2)
                MascotBadge(level: pestLevel).frame(width: 136, height: 78)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(showsMascot ? 16 : 0)
        .foregroundStyle(showsMascot ? Color.patchInk : Color.primary)
        .background {
            if showsMascot {
                RoundedRectangle(cornerRadius: 10).fill(Color.patchPaper)
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.patchInk.opacity(0.35)) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// The patch scurries while Spotlight is busy and carries a stamp with the pest level.
private struct MascotBadge: View {
    let level: PestLevel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.35, paused: reduceMotion || !scurries)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate / 0.35)
            PestBadge(pose: level == .gone ? .bellyUp : .running)
                .offset(x: jitter(tick), y: jitter(tick &+ 11) * 0.6)
                .animation(.linear(duration: 0.3), value: tick)
        }
        .overlay(alignment: .bottomTrailing) {
            if let level { PestStamp(level: level).offset(x: 8, y: 7) }
        }
    }

    private var scurries: Bool { level == .active || level == .infestation }

    private func jitter(_ tick: Int) -> CGFloat { CGFloat((tick * 7 % 5) - 2) * 0.8 }
}

private struct PestStamp: View {
    let level: PestLevel

    private var ink: Color {
        switch level {
        // The label is cream in both appearances, so `leaf`, which lightens in dark mode, would fade.
        case .gone, .clear: return .evergreen
        case .active: return Color(red: 0.78, green: 0.47, blue: 0.03)
        case .infestation: return Color(red: 0.81, green: 0.30, blue: 0.19)
        }
    }

    var body: some View {
        Text(level.rawValue.uppercased())
            .font(.system(size: 10, weight: .heavy, design: .monospaced)).tracking(1.1)
            .foregroundStyle(ink)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Color.fieldPaper))
            .overlay(Capsule().strokeBorder(ink, lineWidth: 1.5))
            .rotationEffect(.degrees(-7))
            .accessibilityLabel("Pest level: \(level.rawValue)")
            .help(level == .gone ? "Indexing is off on every visible disk, and the indexer is quiet."
                                 : "Spotlight Indexer CPU in the latest sample: \(level.rawValue)")
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color
    /// The value is an earlier reading, kept because the latest one failed.
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            HStack(spacing: 9) {
                Circle().fill(stale ? Color.secondary : tint).frame(width: 8, height: 8)
                Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
                    .tracking(-0.5).monospacedDigit()
                    .foregroundStyle(stale ? Color.secondary : Color.primary)
                    .accessibilityLabel(stale ? "\(value), last reading" : value)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.fieldRule) }
        .accessibilityElement(children: .combine)
    }
}

struct ActionGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                Text(title).font(.system(size: 15, weight: .bold, design: .serif))
                Rectangle().fill(Color.fieldRule).frame(height: 1).accessibilityHidden(true)
            }
            VStack(spacing: 0) { content }
                .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.fieldRule) }
        }
    }
}

struct ActionRow: View {
    let title: String
    let detail: String
    let button: String
    var destructive = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button(role: destructive ? .destructive : nil, action: action) {
                // An explicit colour overrides the system's disabled styling, even
                // `Color.primary`, and macOS does not tint destructive push buttons by
                // itself. Apply red only while the row is enabled; otherwise leave the
                // label to the system, which dims it when the row is disabled.
                if destructive && isEnabled {
                    Text(button).foregroundStyle(Color.destructive)
                } else {
                    Text(button)
                }
            }
            // The visible label stays the spoken one, so Voice Control accepts what is on screen.
            .accessibilityHint(detail)
        }.padding(.horizontal, 16).padding(.vertical, 13)
    }
}
