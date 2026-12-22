import SwiftUI

/// A clamped page window over an already-loaded list (client-side pagination).
struct PageWindow: Equatable, Sendable {
    let total: Int
    let pageSize: Int
    let page: Int

    init(total: Int, pageSize: Int, requestedPage: Int) {
        let size = max(pageSize, 1)
        self.total = max(total, 0)
        self.pageSize = size
        let lastPage = max((self.total - 1) / size, 0)
        self.page = min(max(requestedPage, 0), lastPage)
    }

    var pageCount: Int { max((total + pageSize - 1) / pageSize, 1) }
    var range: Range<Int> { min(page * pageSize, total)..<min((page + 1) * pageSize, total) }
    var hasPrevious: Bool { page > 0 }
    var hasNext: Bool { page < pageCount - 1 }

    /// `11–20 of 87`
    var label: String {
        guard !range.isEmpty else { return "0 of 0" }
        return "\(range.lowerBound + 1)–\(range.upperBound) of \(total.formatted())"
    }

    var spokenLabel: String {
        guard !range.isEmpty else { return "none" }
        return "\(range.lowerBound + 1) to \(range.upperBound) of \(total)"
    }
}

/// Shows `pageSize` items at a time with an interactive Family-style pill pager underneath.
///
/// Includes Prev/Next circular tactile buttons, animated expanding capsule page dots, and a
/// tap-to-jump Page Tray when there are 3+ pages so users never have to mash "Next" repeatedly.
struct PagedSection<Item, Content: View>: View {
    let items: [Item]
    var pageSize: Int = 10
    /// Plural noun used for VoiceOver, e.g. `tracks`.
    let itemNoun: String
    /// Called after the page changes so the host can scroll the section header back into view.
    var onPageChange: (() -> Void)? = nil
    @ViewBuilder let content: (_ pageItems: [Item], _ offset: Int) -> Content

    @State private var page = 0
    @State private var incomingEdge: Edge = .trailing
    @State private var showPageJumper = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bandPaint) private var paint

    var body: some View {
        let window = PageWindow(total: items.count, pageSize: pageSize, requestedPage: page)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                content(Array(items[window.range]), window.range.lowerBound)
                    .id(window.page)
                    .transition(reduceMotion ? .opacity : .push(from: incomingEdge))
            }
            .clipped()

            if window.pageCount > 1 {
                SectionPager(
                    window: window,
                    itemNoun: itemNoun,
                    onStep: { step in go(to: window.page + step, from: window) },
                    onTapJump: window.pageCount > 2 ? { showPageJumper = true } : nil
                )
            }
        }
        .sensoryFeedback(.selection, trigger: window.page)
        .sheet(isPresented: $showPageJumper) {
            PageJumperTray(
                window: window,
                itemNoun: itemNoun,
                pageSize: pageSize
            ) { targetPage in
                showPageJumper = false
                go(to: targetPage, from: window)
            }
            .band(paint)
        }
    }

    private func go(to requested: Int, from window: PageWindow) {
        let next = PageWindow(total: items.count, pageSize: pageSize, requestedPage: requested)
        guard next.page != window.page else { return }
        incomingEdge = next.page > window.page ? .trailing : .leading
        Task { @MainActor in
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                page = next.page
            }
            onPageChange?()
            AccessibilityNotification.Announcement("Showing \(itemNoun) \(next.spokenLabel)").post()
        }
    }
}

/// Tactile circular prev/next pager with animated capsule page dots and jump-to-page trigger.
struct SectionPager: View {
    let window: PageWindow
    let itemNoun: String
    let onStep: (Int) -> Void
    var onTapJump: (() -> Void)? = nil

    @Environment(\.bandPaint) private var paint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            EditorialRule(subtle: true)
            HStack(spacing: 10) {
                stepButton(
                    systemImage: "chevron.left",
                    isEnabled: window.hasPrevious,
                    label: "Previous \(itemNoun)"
                ) {
                    onStep(-1)
                }

                Spacer(minLength: 4)

                centerIndicator

                Spacer(minLength: 4)

                stepButton(
                    systemImage: "chevron.right",
                    isEnabled: window.hasNext,
                    label: "Next \(itemNoun)"
                ) {
                    onStep(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var centerIndicator: some View {
        let badge = VStack(spacing: 5) {
            if window.pageCount <= 6 {
                HStack(spacing: 5) {
                    ForEach(0..<window.pageCount, id: \.self) { idx in
                        Capsule()
                            .fill(idx == window.page ? paint.pop : RewindColor.rule)
                            .frame(width: idx == window.page ? 18 : 6, height: 6)
                            .animation(
                                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.76),
                                value: window.page
                            )
                    }
                }
                .accessibilityHidden(true)
            }
            HStack(spacing: 4) {
                Text(window.label)
                    .font(RewindFont.monoSmallBold)
                    .monospacedDigit()
                    .foregroundStyle(RewindColor.inkMuted)
                    .contentTransition(.numericText())
                if onTapJump != nil && window.pageCount > 6 {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(RewindColor.inkSubtle)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: RewindMetrics.minTapTarget)
        .contentShape(Capsule())

        if let onTapJump {
            Button(action: onTapJump) {
                badge
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel("\(itemNoun.capitalized) \(window.spokenLabel)")
            .accessibilityValue("Page \(window.page + 1) of \(window.pageCount)")
            .accessibilityHint("Double tap to jump to another page")
        } else {
            badge
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(itemNoun.capitalized) \(window.spokenLabel)")
                .accessibilityValue("Page \(window.page + 1) of \(window.pageCount)")
        }
    }

    private func stepButton(
        systemImage: String,
        isEnabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isEnabled ? RewindColor.ink : RewindColor.inkSubtle)
                .frame(width: 36, height: 36)
                .background(isEnabled ? RewindColor.surface : RewindColor.surface.opacity(0.45), in: Circle())
                .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
                .contentShape(Circle())
        }
        .buttonStyle(TactilePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(label)
    }
}

/// Family-style floating tray to jump straight to any page of a long ranked list.
private struct PageJumperTray: View {
    let window: PageWindow
    let itemNoun: String
    let pageSize: Int
    let onSelectPage: (Int) -> Void

    @Environment(\.bandPaint) private var paint

    private let columns = [
        GridItem(.adaptive(minimum: 84), spacing: 8),
    ]

    var body: some View {
        FamilyTray(
            title: "Jump to page",
            subtitle: "\(window.total.formatted()) \(itemNoun) · \(window.pageCount) pages",
            systemImage: "square.stack.3d.up"
        ) {
            let grid = LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<window.pageCount, id: \.self) { idx in
                    let start = idx * pageSize + 1
                    let end = min((idx + 1) * pageSize, window.total)
                    let isSelected = idx == window.page
                    Button {
                        onSelectPage(idx)
                    } label: {
                        VStack(spacing: 2) {
                            Text("Page \(idx + 1)")
                                .font(RewindFont.pillLabel)
                                .foregroundStyle(isSelected ? RewindColor.primaryActionInk : RewindColor.ink)
                            Text("\(start)–\(end)")
                                .font(RewindFont.monoMicro)
                                .monospacedDigit()
                                .foregroundStyle(
                                    isSelected ? RewindColor.primaryActionInk.opacity(0.8) : RewindColor.inkMuted
                                )
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 50)
                        .background(
                            isSelected ? RewindColor.primaryAction : RewindColor.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }
                    .buttonStyle(TactilePressStyle())
                    .accessibilityLabel("Page \(idx + 1), \(itemNoun) \(start) to \(end)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            if window.pageCount > 12 {
                ScrollView { grid }
                    .frame(maxHeight: 280)
            } else {
                grid
            }
        }
    }
}

/// Recent-scrobble rows shared by Overview and the Artist / Album drill-downs.
struct ListenListView: View {
    let listens: [Listen]
    var timestampStyle: ListenTimestampStyle = .relative
    var landings: Landings? = nil
    var onTapArtwork: ((String, String, String?) -> Void)? = nil

    var body: some View {
        EditorialRows(items: listens) { _, listen in
            NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                ListenRowView(listen: listen, timestampStyle: timestampStyle, onTapArtwork: onTapArtwork)
            }
            .buttonStyle(.plain)
            .landing(listen, in: landings)
        }
    }
}
