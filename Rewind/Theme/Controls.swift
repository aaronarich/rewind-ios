import SwiftUI

// MARK: - Tactile Press Physics

/// Family.co-inspired physical press response: subtle spring compression under the thumb,
/// automatically calming to a gentle opacity dip under Reduce Motion.
struct TactilePressStyle: ButtonStyle {
    var scale: CGFloat = 0.968
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

// MARK: - Hit Targets

extension View {
    /// Ensures a compact control has at least a 44×44pt hit target cleanly without layout churn.
    func minimumHitArea(
        width: CGFloat = RewindMetrics.minTapTarget,
        height: CGFloat = RewindMetrics.minTapTarget
    ) -> some View {
        frame(minWidth: width, minHeight: height)
            .contentShape(Rectangle())
    }
}

// MARK: - Elevated Card Surface

/// Rounded elevated card replacing sharp 1px brutalist boxes and Liquid Glass containers.
struct FamilyCard<Content: View>: View {
    var padding: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RewindMetrics.cardRadius, style: .continuous)
        content()
            .padding(padding)
            .background(RewindColor.card, in: shape)
            .overlay(
                shape.strokeBorder(RewindColor.rule, lineWidth: 1)
            )
            .shadow(
                color: colorScheme == .light ? Color.black.opacity(0.045) : Color.clear,
                radius: 12,
                x: 0,
                y: 4
            )
    }
}

// MARK: - Buttons & Action Chips

enum FamilyButtonVariant {
    case primary
    case brand
    case secondary
    case destructive
}

/// Primary tactile capsule CTA replacing `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)`.
struct FamilyButton: View {
    let title: String
    var systemImage: String? = nil
    var variant: FamilyButtonVariant = .primary
    var isBusy: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    DitherLoader(size: 16, tint: foreground)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(RewindFont.buttonLabel)
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background(background, in: Capsule())
            .overlay(
                Capsule().strokeBorder(borderColor, lineWidth: borderColor == .clear ? 0 : 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressStyle())
        .disabled(!isEnabled || isBusy)
    }

    private var foreground: Color {
        if !isEnabled { return RewindColor.inkSubtle }
        switch variant {
        case .primary: return RewindColor.primaryActionInk
        case .brand: return .white
        case .secondary: return RewindColor.ink
        case .destructive: return RewindColor.danger
        }
    }

    private var background: Color {
        if !isEnabled { return RewindColor.surface }
        switch variant {
        case .primary: return RewindColor.primaryAction
        case .brand: return RewindColor.brand
        case .secondary: return RewindColor.surface
        case .destructive: return RewindColor.danger.opacity(0.12)
        }
    }

    private var borderColor: Color {
        if !isEnabled { return RewindColor.subtleRule }
        switch variant {
        case .primary, .brand: return .clear
        case .secondary: return RewindColor.rule
        case .destructive: return RewindColor.danger.opacity(0.24)
        }
    }
}

/// Playful rounded action chip replacing boxy uppercase `TagButton` (`Reset`, `All years`, `Load older`).
/// Always provides a native 44pt minimum touch target.
struct TagButton: View {
    let title: String
    var systemImage: String? = nil
    var iconEdge: HorizontalEdge = .leading
    var isEnabled: Bool = true
    let action: () -> Void

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage, iconEdge == .leading {
                    icon(systemImage)
                }
                Text(title)
                    .font(RewindFont.pillLabel)
                    .lineLimit(1)
                if let systemImage, iconEdge == .trailing {
                    icon(systemImage)
                }
            }
            .foregroundStyle(isEnabled ? paint.accent : RewindColor.inkSubtle)
            .padding(.horizontal, 14)
            .frame(height: RewindMetrics.tagHeight)
            .background(isEnabled ? paint.soft : RewindColor.surface, in: Capsule())
            .frame(minHeight: RewindMetrics.minTapTarget)
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 11, weight: .bold))
            .accessibilityHidden(true)
    }
}

/// Tactile pill button that triggers a Family Tray (filter, sort, date picker) or quick step.
struct FilterPillButton: View {
    var title: String? = nil
    var systemImage: String? = nil
    var showsChevron: Bool = false
    var isActive: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                if let title {
                    Text(title)
                        .font(RewindFont.pillLabel)
                        .lineLimit(1)
                }
                if showsChevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .opacity(0.75)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isActive ? RewindColor.primaryActionInk : RewindColor.ink)
            .padding(.horizontal, title == nil ? 0 : 14)
            .frame(minWidth: title == nil ? 38 : nil)
            .frame(height: 38)
            .background(
                isActive ? RewindColor.primaryAction : RewindColor.card,
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(isActive ? Color.clear : RewindColor.rule, lineWidth: 1)
            )
            .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
            .contentShape(Capsule())
        }
        .buttonStyle(TactilePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Accent text link with a full 44pt hit target (`by Radiohead →`).
struct InlineLinkLabel: View {
    let text: String
    var font: Font = RewindFont.bodyMedium
    var color: Color? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color ?? paint.accent)
            .lineLimit(1)
            .frame(minHeight: RewindMetrics.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// Rounded play-count badge tinted with the current section's band color.
struct PlayCountBadge: View {
    let plays: Int

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Text(plays.formatted())
            .font(RewindFont.monoLabelBold)
            .monospacedDigit()
            .foregroundStyle(paint.accent)
            .lineLimit(1)
            .frame(minWidth: 30)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(paint.soft, in: Capsule())
            .accessibilityLabel(RewindFormat.plays(plays))
    }
}

/// `01`-style rank in a fixed-width column so titles line up down the list.
struct RankLabel: View {
    let rank: Int

    var body: some View {
        Text(String(format: "%02d", rank))
            .font(RewindFont.monoSmallBold)
            .monospacedDigit()
            .foregroundStyle(RewindColor.inkSubtle)
            .frame(minWidth: RewindMetrics.rankWidth, alignment: .leading)
    }
}

/// Smooth rounded proportion bar scaled against the top item in a ranking.
struct ProportionBar: View {
    let value: Int
    let peak: Int
    var height: CGFloat = 5
    var track: Color? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Capsule()
            .fill(track ?? paint.soft)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(paint.pop)
                        .frame(width: max(height, proxy.size.width * fraction))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: fraction)
            .accessibilityHidden(true)
    }

    private var fraction: Double {
        guard peak > 0 else { return 0 }
        return min(1, max(0.03, Double(value) / Double(peak)))
    }
}

/// Rows separated by crisp hairline dividers inside a card.
struct EditorialRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (_ index: Int, _ item: Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(index, item)
                if index < items.count - 1 {
                    EditorialRule(subtle: true)
                        .padding(.leading, RewindMetrics.cardPadding)
                }
            }
        }
    }
}

// MARK: - Family.co Sliding Segmented Control

/// Fluid tactile sliding segmented control replacing `GlassSegmentedBar`.
/// One warm recessed pill track with an elevated sliding active thumb powered by `matchedGeometryEffect`.
struct FamilySegmentedControl<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var accessibilityTitle: ((Option) -> String)? = nil
    /// Optional per-option tint dot or active thumb color.
    var activeFill: Color = RewindColor.card
    var activeInk: Color = RewindColor.ink

    @Namespace private var thumbNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option
                Button {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.30, dampingFraction: 0.78)) {
                        selection = option
                    }
                } label: {
                    Text(title(option))
                        .font(RewindFont.pillLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isSelected ? activeInk : RewindColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: RewindMetrics.pillHeight)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(activeFill)
                                    .shadow(
                                        color: colorScheme == .light ? Color.black.opacity(0.08) : Color.clear,
                                        radius: 4,
                                        x: 0,
                                        y: 1
                                    )
                                    .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                            }
                        }
                        .frame(minHeight: RewindMetrics.minTapTarget)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilityTitle?(option) ?? title(option))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RewindColor.surface, in: Capsule())
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Tactile time-range switcher (`7D · 30D · 90D · 365D · All`).
struct RangeSwitcherBar: View {
    @Binding var selection: StatsRange

    var body: some View {
        FamilySegmentedControl(
            options: StatsRange.allCases,
            selection: $selection,
            title: { $0 == .all ? "All" : $0.label },
            accessibilityTitle: { $0.spokenLabel },
            activeFill: RewindColor.primaryAction,
            activeInk: RewindColor.primaryActionInk
        )
    }
}

// MARK: - Zoom Navigation Transition Plumbing

extension EnvironmentValues {
    @Entry var zoomNamespace: Namespace.ID? = nil
}

extension View {
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func zoomDestination(id: String?, in namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
