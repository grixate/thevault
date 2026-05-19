import SwiftUI
import VaultCore

enum VaultDesign {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 8
        static let overlay: CGFloat = 14
    }

    enum Typography {
        static let title = Font.title3.weight(.semibold)
        static let heading = Font.headline
        static let body = Font.body
        static let bodySmall = Font.callout
        static let caption = Font.caption
        static let mono = Font.system(.caption, design: .monospaced)
    }

    enum Colors {
        static let backgroundPrimary = Color(nsColor: .textBackgroundColor)
        static let backgroundSecondary = Color(nsColor: .windowBackgroundColor)
        static let surfacePrimary = Color(nsColor: .controlBackgroundColor)
        static let surfaceElevated = Color(nsColor: .windowBackgroundColor)
        static let borderSubtle = Color.secondary.opacity(0.16)
        static let borderStrong = Color.secondary.opacity(0.28)
        static let textPrimary = Color.primary
        static let textSecondary = Color.secondary
        static let textTertiary = Color.secondary.opacity(0.72)
        static let warning = Color.orange
        static let success = Color.green
        static let error = Color.red
        static let info = Color.blue

        static func accent(_ choice: VaultAccentChoice) -> Color {
            switch choice {
            case .blue:
                return Color.blue
            case .indigo:
                return Color.indigo
            case .graphite:
                return Color(nsColor: .controlAccentColor)
            }
        }

        static func object(_ type: VaultObjectType) -> Color {
            switch type {
            case .idea:
                return .indigo
            case .question:
                return .blue
            case .decision:
                return .green
            case .task:
                return .orange
            case .claim:
                return .purple
            case .concept:
                return .teal
            case .source:
                return .gray
            }
        }
    }

    static func shadow(colorScheme: ColorScheme, reducedTransparency: Bool) -> some ShapeStyle {
        reducedTransparency ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Color.black.opacity(colorScheme == .dark ? 0.38 : 0.12))
    }
}

struct VaultPanelBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous)
                        .fill(VaultDesign.Colors.surfaceElevated)
                } else {
                    RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous)
                        .fill(.regularMaterial)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: VaultDesign.Radius.medium, style: .continuous)
                    .stroke(VaultDesign.Colors.borderSubtle)
            }
    }
}

extension View {
    func vaultPanel() -> some View {
        modifier(VaultPanelBackground())
    }
}

struct VaultIconButton: View {
    let title: String
    let systemImage: String
    var role: ButtonRole?
    var action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }
}

struct VaultStatusBadge: View {
    var text: String
    var color: Color = VaultDesign.Colors.info
    var systemImage: String?

    var body: some View {
        HStack(spacing: VaultDesign.Space.xxs) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
        }
        .font(VaultDesign.Typography.caption)
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: VaultDesign.Radius.small, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: VaultDesign.Radius.small, style: .continuous)
                .stroke(color.opacity(0.18))
        }
    }
}

struct VaultObjectTypeBadge: View {
    var type: VaultObjectType

    var body: some View {
        VaultStatusBadge(
            text: type.rawValue.capitalized,
            color: VaultDesign.Colors.object(type),
            systemImage: icon
        )
    }

    private var icon: String {
        switch type {
        case .idea: "lightbulb"
        case .question: "questionmark.circle"
        case .decision: "checkmark.seal"
        case .task: "checklist"
        case .claim: "quote.bubble"
        case .concept: "circle.hexagongrid"
        case .source: "doc.text"
        }
    }
}

struct VaultSectionHeader: View {
    var title: String
    var detail: String?

    var body: some View {
        HStack {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct VaultEmptyStateView: View {
    var title: String
    var message: String
    var systemImage: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: VaultDesign.Space.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(.secondary)
            Text(title)
                .font(VaultDesign.Typography.heading)
            Text(message)
                .font(VaultDesign.Typography.bodySmall)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(VaultDesign.Space.xxl)
        .frame(maxWidth: 360)
        .accessibilityElement(children: .combine)
    }
}

struct VaultInspectorSection<Content: View>: View {
    var title: String
    var detail: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: VaultDesign.Space.sm) {
            VaultSectionHeader(title: title, detail: detail)
            content
        }
    }
}

struct VaultCommandResultRow: View {
    var title: String
    var subtitle: String?
    var systemImage: String
    var isSelected: Bool

    var body: some View {
        HStack(spacing: VaultDesign.Space.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(.horizontal, VaultDesign.Space.sm)
        .padding(.vertical, VaultDesign.Space.xs)
        .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: VaultDesign.Radius.small, style: .continuous))
        .contentShape(Rectangle())
    }
}
