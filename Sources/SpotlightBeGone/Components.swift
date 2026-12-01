import SwiftUI

extension Color {
    static let evergreen = Color(red: 0.07, green: 0.24, blue: 0.21)
    static let leaf = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.48, green: 0.85, blue: 0.72, alpha: 1)
            : NSColor(srgbRed: 0.08, green: 0.39, blue: 0.30, alpha: 1)
    })
    static let cardFill = Color(nsColor: .controlBackgroundColor)
}

struct PageHeader: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(Color.leaf)
                Text(title).font(.system(size: 29, weight: .semibold)).tracking(-0.8)
            }
            Text(subtitle).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 9) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(value).font(.system(size: 21, weight: .semibold)).tracking(-0.4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)) }
        .accessibilityElement(children: .combine)
    }
}

struct ActionGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            VStack(spacing: 0) { content }
                .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)) }
        }
    }
}

struct ActionRow: View {
    let title: String
    let detail: String
    let button: String
    var destructive = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Button(action: action) {
                Text(button).foregroundStyle(destructive ? Color.red : Color.primary)
            }
            .accessibilityLabel(title)
        }.padding(.horizontal, 16).padding(.vertical, 13)
    }
}
