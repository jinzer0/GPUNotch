import SwiftUI

// Use the property wrapper when the command-line SwiftUI macro is unavailable.
typealias ViewState<Value> = State<Value>

enum DashboardPalette {
    static let background = Color(red: 0.066, green: 0.080, blue: 0.094)
    static let surface = Color(red: 0.098, green: 0.115, blue: 0.133)
    static let summary = Color(red: 0.096, green: 0.160, blue: 0.164)
    static let control = Color(red: 0.138, green: 0.160, blue: 0.183)
    static let border = Color(red: 0.180, green: 0.205, blue: 0.232)
    static let primary = Color(red: 0.940, green: 0.956, blue: 0.965)
    static let secondary = Color(red: 0.658, green: 0.709, blue: 0.749)
    static let accent = Color(red: 0.416, green: 0.877, blue: 0.760)
    static let warning = Color(red: 0.970, green: 0.760, blue: 0.438)
    static let danger = Color(red: 0.990, green: 0.544, blue: 0.578)
}

struct DashboardDivider: View {
    var body: some View {
        DashboardPalette.border
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

struct NotchedChipSymbol: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: MenuBarIcon.image)
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct DashboardEmblem: View {
    let size: CGFloat
    let symbolSize: CGFloat

    var body: some View {
        NotchedChipSymbol(size: symbolSize)
            .foregroundStyle(DashboardPalette.accent)
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size / 3.5)
                    .fill(DashboardPalette.accent.opacity(0.11))
                    .strokeBorder(DashboardPalette.accent.opacity(0.27), lineWidth: 1)
            }
    }
}

struct DashboardIconButton: View {
    let label: String
    let symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(DashboardActionStyle(iconOnly: true))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct DashboardActionStyle: ButtonStyle {
    var prominent = false
    var iconOnly = false
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        LabelBody(configuration: configuration, prominent: prominent, iconOnly: iconOnly, tint: tint)
    }

    private struct LabelBody: View {
        let configuration: Configuration
        let prominent: Bool
        let iconOnly: Bool
        let tint: Color?

        @Environment(\.isEnabled) private var isEnabled
        @ViewState private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: iconOnly ? 13 : 12, weight: .semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, iconOnly ? 0 : 10)
                .padding(.vertical, iconOnly ? 0 : 7)
                .background(background, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .opacity(isEnabled ? 1 : 0.38)
        }

        private var foreground: Color {
            if prominent { return DashboardPalette.background }
            if let tint { return tint }
            return hovering ? DashboardPalette.primary : DashboardPalette.secondary
        }

        private var background: Color {
            if prominent {
                return DashboardPalette.accent.opacity(configuration.isPressed ? 0.75 : hovering ? 0.92 : 1)
            }
            if configuration.isPressed { return DashboardPalette.border }
            return hovering && isEnabled ? DashboardPalette.control : .clear
        }
    }
}

struct DashboardSubpage<Content: View>: View {
    let title: String
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                DashboardIconButton(label: "Back to dashboard", symbol: "chevron.left", action: onClose)
                    .accessibilityIdentifier("dashboard.back")
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 16)

            DashboardDivider()

            ScrollView {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

struct DashboardFormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)
                .background {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(DashboardPalette.surface)
                        .strokeBorder(DashboardPalette.border, lineWidth: 1)
                }
        }
    }
}
