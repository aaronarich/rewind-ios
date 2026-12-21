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
/// The pager only appears when there is more than one page, so short lists stay untouched.
struct PagedSection<Item, Content: View>: View {
    let items: [Item]
    var pageSize: Int = 10
    /// Plural noun used for VoiceOver, e.g. `tracks`.
    let itemNoun: String
    /// Called after the page changes so the host can scroll the section header back into view.
    var onPageChange: (() -> Void)? = nil
    @ViewBuilder let content: (_ pageItems: [Item], _ offset: Int) -> Content

    @State private var page = 0

    var body: some View {
        let window = PageWindow(total: items.count, pageSize: pageSize, requestedPage: page)
        VStack(spacing: 0) {
            content(Array(items[window.range]), window.range.lowerBound)
            if window.pageCount > 1 {
                SectionPager(window: window, itemNoun: itemNoun) { step in
                    let next = PageWindow(total: items.count, pageSize: pageSize, requestedPage: window.page + step)
                    guard next.page != window.page else { return }
                    page = next.page
                    onPageChange?()
                    AccessibilityNotification.Announcement("Showing \(itemNoun) \(next.spokenLabel)").post()
                }
            }
        }
        .sensoryFeedback(.selection, trigger: window.page)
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
                stepButton(title: "← Prev", step: -1, enabled: window.hasPrevious, label: "Previous \(itemNoun)")
                Spacer(minLength: 4)
                VStack(spacing: 2) {
                    Text(window.label.uppercased())
                        .font(RewindFont.monoLabelBold)
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.ink)
                    Text("PAGE \(window.page + 1) / \(window.pageCount)")
                        .font(RewindFont.mono(9))
                        .monospacedDigit()
                        .foregroundStyle(RewindColor.inkSubtle)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(itemNoun.capitalized) \(window.spokenLabel)")
                .accessibilityValue("Page \(window.page + 1) of \(window.pageCount)")
                Spacer(minLength: 4)
                stepButton(title: "Next →", step: 1, enabled: window.hasNext, label: "Next \(itemNoun)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .background(RewindColor.surface)
    }

    private func stepButton(title: String, step: Int, enabled: Bool, label: String) -> some View {
        Button {
            onStep(step)
        } label: {
            Text(title.uppercased())
                .font(RewindFont.monoLabelBold)
                .foregroundStyle(enabled ? RewindColor.accent : RewindColor.inkSubtle)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(enabled ? RewindColor.brandSoft : Color.clear)
                .overlay(
                    Rectangle().strokeBorder(enabled ? RewindColor.accent : RewindColor.subtleRule, lineWidth: 1)
                )
                .frame(minWidth: 76, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// Recent-scrobble rows shared by the Artist, Album, and Track drill-downs.
struct ListenListView: View {
    let listens: [Listen]
    var timestampStyle: ListenTimestampStyle = .relative
    var linksToTrack: Bool = true
    var onTapArtwork: ((String, String, String?) -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(listens.enumerated()), id: \.element.id) { index, listen in
                if linksToTrack {
                    NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                        ListenRowView(listen: listen, timestampStyle: timestampStyle, onTapArtwork: onTapArtwork)
                    }
                    .buttonStyle(.plain)
                } else {
                    ListenRowView(listen: listen, timestampStyle: timestampStyle, onTapArtwork: onTapArtwork)
                }
                if index < listens.count - 1 {
                    EditorialRule(subtle: true)
                }
            }
        }
    }
}
