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

/// Shows `pageSize` items at a time with an editorial Prev / Next pager underneath.
///
/// The full list is already in memory (the server response is cached whole in SQLite), so paging
/// is instant and works offline. The pager only appears when there is more than one page.
/// Pages slide in from the side they come from; with Reduce Motion they cross-fade instead.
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let window = PageWindow(total: items.count, pageSize: pageSize, requestedPage: page)
        VStack(spacing: 0) {
            // ZStack so the outgoing and incoming pages overlap during the slide instead of stacking.
            ZStack(alignment: .top) {
                content(Array(items[window.range]), window.range.lowerBound)
                    .id(window.page)
                    .transition(reduceMotion ? .opacity : .push(from: incomingEdge))
            }
            .clipped()

            if window.pageCount > 1 {
                SectionPager(window: window, itemNoun: itemNoun) { step in
                    go(to: window.page + step, from: window)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: window.page)
    }

    private func go(to requested: Int, from window: PageWindow) {
        let next = PageWindow(total: items.count, pageSize: pageSize, requestedPage: requested)
        guard next.page != window.page else { return }
        // The outgoing page captured its transition on the previous render, so the direction has
        // to be committed one pass before the page flips or it would exit the wrong way.
        incomingEdge = next.page > window.page ? .trailing : .leading
        Task { @MainActor in
            withAnimation(.snappy(duration: 0.3)) {
                page = next.page
            }
            onPageChange?()
            AccessibilityNotification.Announcement("Showing \(itemNoun) \(next.spokenLabel)").post()
        }
    }
}

/// `← PREV   11–20 OF 87   NEXT →` strip with full 44pt touch targets.
struct SectionPager: View {
    let window: PageWindow
    let itemNoun: String
    let onStep: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            EditorialRule(subtle: true)
            HStack(spacing: 8) {
                TagButton(title: "Prev", systemImage: "arrow.left", isEnabled: window.hasPrevious) {
                    onStep(-1)
                }
                .accessibilityLabel("Previous \(itemNoun)")

                Spacer(minLength: 4)

                VStack(spacing: 2) {
                    Text(window.label.uppercased())
                        .font(RewindFont.monoLabelBold)
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.ink)
                        .contentTransition(.numericText())
                    Text("PAGE \(window.page + 1) / \(window.pageCount)")
                        .font(RewindFont.monoMicro)
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.inkSubtle)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(itemNoun.capitalized) \(window.spokenLabel)")
                .accessibilityValue("Page \(window.page + 1) of \(window.pageCount)")

                Spacer(minLength: 4)

                TagButton(
                    title: "Next",
                    systemImage: "arrow.right",
                    iconEdge: .trailing,
                    isEnabled: window.hasNext
                ) {
                    onStep(1)
                }
                .accessibilityLabel("Next \(itemNoun)")
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .frame(height: 52)
        }
        .background(RewindColor.surface)
    }
}

/// Recent-scrobble rows shared by Overview and the Artist / Album drill-downs.
struct ListenListView: View {
    let listens: [Listen]
    var timestampStyle: ListenTimestampStyle = .relative
    /// Set where new plays turn up at the top while the list is on screen, so they can drop into place.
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
