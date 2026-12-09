import AppKit
import FlowCore
import SwiftUI

// MARK: - Quantumult X × Apple Native Design Tokens

enum FlowColors {
    /// Adaptive dynamic color helper ensuring pure neutral Light & OLED Dark with zero muddy blue tint.
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    static func hex(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }

    // Pure Neutral Surfaces (Apple Light #F2F2F7/#FFFFFF · OLED Neutral Dark #0B0B0D/#1C1C1E)
    static let canvas = dynamic(light: hex(0xF2F2F7), dark: hex(0x0B0B0D))
    static let surface = dynamic(light: hex(0xFFFFFF), dark: hex(0x1C1C1E))
    static let surfaceElevated = dynamic(light: hex(0xFFFFFF), dark: hex(0x262629))
    static let surfaceSubtle = dynamic(light: hex(0xEAEAEE), dark: hex(0x2C2C2E))
    static let hairline = dynamic(light: hex(0x3C3C43, alpha: 0.12), dark: hex(0xFFFFFF, alpha: 0.09))
    static let topRim = dynamic(light: hex(0xFFFFFF, alpha: 0.9), dark: hex(0xFFFFFF, alpha: 0.08))
    static let rowHighlight = dynamic(light: hex(0x007AFF, alpha: 0.10), dark: hex(0x0A84FF, alpha: 0.18))

    // Typography Ink
    static let inkPrimary = dynamic(light: hex(0x1C1C1E), dark: hex(0xFFFFFF))
    static let inkSecondary = dynamic(light: hex(0x6E6E73), dark: hex(0x8E8E93))
    static let inkTertiary = dynamic(light: hex(0xAEAEB2), dark: hex(0x636366))

    // Apple System Accent & Semantic Palette
    static let blue = dynamic(light: hex(0x007AFF), dark: hex(0x0A84FF))
    static let green = dynamic(light: hex(0x34C759), dark: hex(0x30D158))
    static let indigo = dynamic(light: hex(0x5856D6), dark: hex(0x5E5CE6))
    static let teal = dynamic(light: hex(0x30B0C7), dark: hex(0x40C8E0))
    static let orange = dynamic(light: hex(0xFF9500), dark: hex(0xFF9F0A))
    static let red = dynamic(light: hex(0xFF3B30), dark: hex(0xFF453A))
    static let purple = dynamic(light: hex(0xAF52DE), dark: hex(0xBF5AF2))
    static let grayTile = dynamic(light: hex(0x8E8E93), dark: hex(0x636366))
}

enum FlowRadius {
    static let control: CGFloat = 8
    static let iconSm: CGFloat = 6
    static let iconMd: CGFloat = 8
    static let iconLg: CGFloat = 10
    static let card: CGFloat = 14
    static let modal: CGFloat = 18
}

// MARK: - Signature Apple / Quantumult X Icon Square

struct AppIconSquare: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.92), color],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.22), radius: 3, y: 1)
    }
}

// MARK: - Clean Inset-Grouped Surface Card

struct InsetGroupedCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .fill(FlowColors.surface)
                    .shadow(color: Color.black.opacity(0.05), radius: 4, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .strokeBorder(FlowColors.hairline, lineWidth: 0.5)
            )
    }
}

// MARK: - Method & Status Badges

struct MethodBadge: View {
    var method: String

    var body: some View {
        let tint = Self.color(method)
        Text(method)
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .frame(minWidth: 44)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    static func color(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return FlowColors.blue
        case "POST": return FlowColors.green
        case "PUT", "PATCH": return FlowColors.orange
        case "DELETE": return FlowColors.red
        case "CONNECT": return FlowColors.inkSecondary
        default: return FlowColors.indigo
        }
    }
}

struct StatusPill: View {
    var flow: Flow
    var showReason: Bool = false

    var body: some View {
        let tint = StatusMark.color(flow)
        let text: String = {
            if let code = flow.statusCode {
                return showReason ? "\(code) \(HTTPStatusText.reason(code))" : "\(code)"
            }
            return FlowListView.phaseText(flow)
        }()
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.13), in: Capsule())
    }
}

// MARK: - Wizard Step Progress Rail

struct StepProgressBar: View {
    var total: Int
    var current: Int
    var labels: [String] = []
    var onSelect: ((Int) -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<total, id: \.self) { index in
                let completed = index < current
                let active = index == current
                VStack(alignment: .leading, spacing: 5) {
                    Capsule()
                        .fill(completed ? FlowColors.green : active ? FlowColors.blue : FlowColors.surfaceSubtle)
                        .frame(height: 3.5)
                    if labels.indices.contains(index) {
                        Text(labels[index])
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? FlowColors.inkPrimary : completed ? FlowColors.green : FlowColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onSelect?(index)
                }
            }
        }
    }
}

// MARK: - Quantumult X Style Module Tile

struct ModuleControlTile: View {
    var symbol: String
    var color: Color
    var title: String
    var subtitle: String
    var active: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    AppIconSquare(symbol: symbol, color: active ? color : FlowColors.grayTile, size: 30)
                    Spacer()
                    Circle()
                        .fill(active ? FlowColors.green : FlowColors.surfaceSubtle)
                        .frame(width: 8, height: 8)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .fill(FlowColors.surface)
                    .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .strokeBorder(active ? color.opacity(0.32) : FlowColors.hairline, lineWidth: active ? 1 : 0.5)
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}
