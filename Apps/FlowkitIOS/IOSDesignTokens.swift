import FlowCore
import SwiftUI
import UIKit

// MARK: - Quantumult X × iOS Native Design Tokens

enum IOSColors {
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let elevated = Color(uiColor: .tertiarySystemGroupedBackground)
    static let separator = Color(uiColor: .separator)

    static let blue = Color(uiColor: .systemBlue)
    static let green = Color(uiColor: .systemGreen)
    static let indigo = Color(uiColor: .systemIndigo)
    static let teal = Color(uiColor: .systemTeal)
    static let orange = Color(uiColor: .systemOrange)
    static let red = Color(uiColor: .systemRed)
    static let gray = Color(uiColor: .systemGray)
}

struct IOSAppIconSquare: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.92), color],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct IOSControlTile: View {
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
                    IOSAppIconSquare(symbol: symbol, color: active ? color : IOSColors.gray, size: 32)
                    Spacer()
                    Circle()
                        .fill(active ? IOSColors.green : Color(uiColor: .systemFill))
                        .frame(width: 8, height: 8)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// True inside a list row that is drawn selected (solid accent fill), so tinted badges switch to white.
private struct FlowRowSelectedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var flowRowSelected: Bool {
        get { self[FlowRowSelectedKey.self] }
        set { self[FlowRowSelectedKey.self] = newValue }
    }
}

struct IOSMethodBadge: View {
    var method: String
    @Environment(\.flowRowSelected) private var rowSelected

    var body: some View {
        let tint = rowSelected ? Color.white : Self.color(method)
        Text(method)
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(rowSelected ? 0.22 : 0.13), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    static func color(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return IOSColors.blue
        case "POST": return IOSColors.green
        case "PUT", "PATCH": return IOSColors.orange
        case "DELETE": return IOSColors.red
        case "CONNECT": return .secondary
        default: return IOSColors.indigo
        }
    }
}

// MARK: - Shared status semantics (same rules as Mac `StatusMark` and Android `statusColor`)

enum IOSStatus {
    static func color(_ flow: Flow) -> Color {
        switch flow.phase {
        case .waitingBreakpoint, .active: return IOSColors.orange
        case .failed, .dropped: return IOSColors.red
        case .complete:
            switch flow.statusCode ?? 0 {
            case 200..<300: return IOSColors.green
            case 300..<400: return IOSColors.blue
            case 400..<500: return IOSColors.orange
            case 500..<600: return IOSColors.red
            default: return .secondary
            }
        }
    }

    static func phaseText(_ flow: Flow) -> String {
        switch flow.phase {
        case .waitingBreakpoint: return "断点"
        case .failed: return "失败"
        case .dropped: return "丢弃"
        case .active: return "…"
        case .complete: return "—"
        }
    }
}

struct IOSBadge: View {
    var text: String
    var tint: Color
    @Environment(\.flowRowSelected) private var rowSelected

    var body: some View {
        let color = rowSelected ? Color.white : tint
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(rowSelected ? 0.22 : 0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Same badge vocabulary and colors as the Mac `FlowBadges`.
struct IOSFlowBadges: View {
    var flow: Flow

    var body: some View {
        if flow.phase == .waitingBreakpoint { IOSBadge(text: "在 Mac 上等待断点", tint: IOSColors.orange) }
        if flow.mappedNote?.hasPrefix("Map Local") == true { IOSBadge(text: "本地 Mock", tint: IOSColors.teal) }
        if flow.mappedNote?.hasPrefix("Map Remote") == true { IOSBadge(text: "转发", tint: IOSColors.indigo) }
        if flow.rewritten && flow.mappedNote == nil { IOSBadge(text: "改写", tint: IOSColors.indigo) }
        if flow.isReplay { IOSBadge(text: "重放", tint: IOSColors.blue) }
        if flow.breakpointNote == "旁路，未解密" { IOSBadge(text: "未解密", tint: .secondary) }
    }
}
