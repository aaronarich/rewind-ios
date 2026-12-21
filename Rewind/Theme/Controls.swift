import SwiftUI

// MARK: - Hit targets

extension View {
    /// Grows the tappable area to at least 44×44pt without changing how much room the view
    /// takes in its layout. Use on compact controls (tags, text links, icon buttons) that sit
    /// in dense editorial rows where a 44pt-tall frame would push the row apart.
    func minimumHitArea(
        width: CGFloat = RewindMetrics.minTapTarget,
        height: CGFloat = RewindMetrics.minTapTarget
    ) -> some View {
        modifier(MinimumHitArea(minWidth: width, minHeight: height))
    }
}

private struct MinimumHitArea: ViewModifier {
    let minWidth: CGFloat
    let minHeight: CGFloat
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let extraX = max(0, (minWidth - size.width) / 2)
        let extraY = max(0, (minHeight - size.height) / 2)
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .padding(.horizontal, extraX)
            .padding(.vertical, extraY)
            .contentShape(Rectangle())
            .padding(.horizontal, -extraX)
            .padding(.vertical, -extraY)
    }
}

// MARK: - Editorial controls

/// Squared, bordered mono button used for secondary actions inside bands
/// (`RESET`, `ALL YEARS`, `LOAD OLDER`, pager steps). Always reaches a 44pt hit target.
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
                Text(title.uppercased())
                    .font(RewindFont.monoLabelBold)
                    .lineLimit(1)
                if let systemImage, iconEdge == .trailing {
                    icon(systemImage)
                }
            }
            .foregroundStyle(isEnabled ? paint.accent : RewindColor.inkSubtle)
            .padding(.horizontal, 12)
            .frame(height: RewindMetrics.tagHeight)
            .background(isEnabled ? paint.soft : Color.clear)
            .overlay(
                Rectangle().strokeBorder(isEnabled ? paint.accent : RewindColor.subtleRule, lineWidth: 1)
            )
            .minimumHitArea()
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 11, weight: .bold))
            .accessibilityHidden(true)
    }
}

/// Accent text link with a full-size hit target (`by Radiohead →`).
struct InlineLinkLabel: View {
    let text: String
    var font: Font = RewindFont.bodyMedium
    /// Defaults to the band's accent.
    var color: Color? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color ?? paint.accent)
            .lineLimit(1)
            .minimumHitArea()
    }
}

/// Bordered play-count chip used at the trailing edge of every ranked row.
struct PlayCountBadge: View {
    let plays: Int

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Text(plays.formatted())
            .font(RewindFont.monoLabelBold)
            .monospacedDigit()
            .foregroundStyle(paint.accent)
            .lineLimit(1)
            .frame(minWidth: 28)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(paint.soft)
            .overlay(Rectangle().strokeBorder(paint.accent, lineWidth: 1))
            .accessibilityLabel(RewindFormat.plays(plays))
    }
}

/// `01`-style rank in a fixed-width column so titles line up down the list.
struct RankLabel: View {
    let rank: Int

    var body: some View {
        Text(String(format: "%02d", rank))
            .font(RewindFont.monoSmall)
            .monospacedDigit()
            .foregroundStyle(RewindColor.inkSubtle)
            .frame(minWidth: RewindMetrics.rankWidth, alignment: .leading)
    }
}

/// Thin proportion bar scaled against the top item in a ranking.
struct ProportionBar: View {
    let value: Int
    let peak: Int
    var height: CGFloat = 4
    /// Defaults to the band's soft wash.
    var track: Color? = nil

    @Environment(\.bandPaint) private var paint

    var body: some View {
        Rectangle()
            .fill(track ?? paint.soft)
            .frame(height: height)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(paint.pop)
                    .scaleEffect(x: fraction, anchor: .leading)
            }
            .accessibilityHidden(true)
    }

    private var fraction: Double {
        guard peak > 0 else { return 0 }
        return min(1, max(0.02, Double(value) / Double(peak)))
    }
}

/// Rows separated by hairline rules, with no rule after the last row
/// (the enclosing band draws its own full-weight rule).
struct EditorialRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (_ index: Int, _ item: Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(index, item)
                if index < items.count - 1 {
                    EditorialRule(subtle: true)
                }
            }
        }
    }
}

// MARK: - Liquid Glass controls

/// Capsule label for `Menu`s and icon buttons that live inside a `GlassEffectContainer`.
/// Per the project's Liquid Glass rule, the glass is applied *inside* the label and is never
/// `.interactive()`, so it cannot swallow the tap of the surrounding plain button or menu.
struct GlassPillLabel: View {
    var title: String? = nil
    var systemImage: String? = nil
    var showsChevron: Bool = false
    var isActive: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .bold))
            }
            if let title {
                Text(title)
                    .font(RewindFont.monoLabelBold)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.8)
            }
        }
        .foregroundStyle(isActive ? Color.white : RewindColor.ink)
        .padding(.horizontal, title == nil ? 0 : 14)
        .frame(minWidth: RewindMetrics.pillHeight)
        .frame(height: RewindMetrics.pillHeight)
        .contentShape(.capsule)
        .glassEffect(isActive ? .regular.tint(RewindColor.brand) : .regular, in: .capsule)
        .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
        .contentShape(Rectangle())
    }
}

/// Full-width Liquid Glass segmented switcher (Overview ranges, Library segments).
struct GlassSegmentedBar<Option: Hashable & Identifiable>: View where Option.ID: Sendable {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var accessibilityTitle: ((Option) -> String)? = nil

    @Namespace private var glassNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(options) { option in
                    let isSelected = selection == option
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            selection = option
                        }
                    } label: {
                        Text(title(option))
                            .font(RewindFont.monoLabelBold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(isSelected ? Color.white : RewindColor.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: RewindMetrics.pillHeight)
                            .contentShape(.capsule)
                            .glassEffect(
                                isSelected ? .regular.tint(RewindColor.brand) : .regular,
                                in: .capsule
                            )
                            .glassEffectID(option.id, in: glassNamespace)
                            .frame(minHeight: RewindMetrics.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accessibilityTitle?(option) ?? title(option))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.vertical, 6)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Interactive Liquid Glass time-range switcher (`7D / 30D / 90D / 365D / ALL`).
struct GlassRangeBar: View {
    @Binding var selection: StatsRange

    var body: some View {
        GlassSegmentedBar(
            options: StatsRange.allCases,
            selection: $selection,
            title: { $0.label },
            accessibilityTitle: { $0.spokenLabel }
        )
    }
}

// MARK: - Zoom navigation transition plumbing

extension EnvironmentValues {
    /// Namespace of the enclosing tab's `NavigationStack`, used to zoom album tiles into
    /// their detail page. `nil` outside a stack that supports it.
    @Entry var zoomNamespace: Namespace.ID? = nil
}

extension View {
    /// Marks this view as the origin of a zoom push for `id` (no-op without a namespace).
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Zooms this destination out of the matching `zoomSource` (default push when `id` is nil).
    @ViewBuilder
    func zoomDestination(id: String?, in namespace: Namespace.ID?) -> some View {
        if let id, let namespace {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
