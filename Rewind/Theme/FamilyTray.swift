import SwiftUI

/// Family.co-inspired dynamic floating bottom tray.
///
/// Replaces nested system dropdown menus and cramped sheets with a smooth, rounded,
/// self-sizing bottom tray featuring a clear icon header, a 44pt circular dismiss button,
/// and spring height transitions when content morphs inside the tray.
struct FamilyTray<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    var accent: Color? = nil
    var onDismiss: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.dismiss) private var dismiss
    @Environment(\.bandPaint) private var paint
    @State private var measuredHeight: CGFloat = 280

    var body: some View {
        let tint = accent ?? paint.accent

        VStack(alignment: .leading, spacing: 18) {
            // Tray Header
            HStack(spacing: 12) {
                if let systemImage {
                    ZStack {
                        Circle()
                            .fill(paint.soft)
                            .frame(width: 38, height: 38)
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                    .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(RewindFont.sectionTitle)
                        .foregroundStyle(RewindColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(RewindFont.caption)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    if let onDismiss {
                        onDismiss()
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(RewindColor.inkMuted)
                        .frame(width: 34, height: 34)
                        .background(RewindColor.surface, in: Circle())
                        .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
                        .contentShape(Circle())
                }
                .buttonStyle(TactilePressStyle())
                .accessibilityLabel("Close \(title)")
            }

            content()
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RewindColor.card)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            if newHeight > 60 {
                measuredHeight = newHeight
            }
        }
        .presentationDetents([.height(min(max(measuredHeight, 180), 620))])
        .presentationCornerRadius(RewindMetrics.trayRadius)
        .presentationDragIndicator(.hidden)
        .presentationBackground(RewindColor.card)
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: measuredHeight)
    }
}

/// Spacious 52pt tappable selection row inside a `FamilyTray`.
struct TrayOptionRow: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    let isSelected: Bool
    var isEnabled: Bool = true
    let action: () -> Void

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? paint.accent : RewindColor.inkMuted)
                        .frame(width: 34, height: 34)
                        .background(
                            isSelected ? paint.soft : RewindColor.surface,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(RewindFont.bodyMedium)
                        .foregroundStyle(isEnabled ? RewindColor.ink : RewindColor.inkSubtle)
                    if let subtitle {
                        Text(subtitle)
                            .font(RewindFont.caption)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack {
                    Circle()
                        .fill(isSelected ? paint.pop : Color.clear)
                        .frame(width: 24, height: 24)
                    Circle()
                        .strokeBorder(isSelected ? Color.clear : RewindColor.rule, lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.white)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isSelected)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .background(
                isSelected ? paint.tint : RewindColor.surface.opacity(0.65),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? paint.accent.opacity(0.45) : Color.clear, lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(TactilePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
