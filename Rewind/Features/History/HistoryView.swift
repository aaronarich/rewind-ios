import SwiftUI

/// Full offline-cached listening archive mirroring `resources/js/pages/History.tsx`.
/// Supports instant FTS5 query filtering, Year / Month / Day narrowing, and Earlier/Later stepping.
struct HistoryView: View {
    @Environment(AppContainer.self) private var container
    @State private var searchText: String = ""
    @State private var period: HistoryPeriod? = nil
    @State private var listens: [Listen] = []
    @State private var totalCount: Int = 0
    @State private var availableYears: [Int] = []
    @State private var lightboxItem: LightboxItem?
    @State private var isLoadingMore = false
    @State private var growOnNextReload = 0

    private let pageSize = 50
    private let monthNames = Calendar.current.monthSymbols

    var body: some View {
        VStack(spacing: 0) {
            // Summary strip
            HStack {
                Text(summaryText)
                    .font(RewindFont.monoSmall)
                    .foregroundStyle(RewindColor.accent)
                    .lineLimit(1)
                Spacer()
                if period != nil || !searchText.isEmpty {
                    Button("RESET") {
                        searchText = ""
                        period = nil
                    }
                    .font(RewindFont.monoLabelBold)
                    .foregroundStyle(RewindColor.ink)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(RewindColor.paper)

            EditorialRule()

            // Liquid Glass Year / Month / Day filter bar
            dateFilterStrip

            EditorialRule()

            if listens.isEmpty {
                ContentUnavailableView {
                    Label(
                        period != nil || !searchText.isEmpty ? "No matching scrobbles" : "No scrobbles yet",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .font(RewindFont.sectionTitle)
                } description: {
                    Text(
                        period != nil || !searchText.isEmpty
                            ? "Try adjusting your search or date filter."
                            : "Sync your Rewind library to browse your archive offline."
                    )
                    .font(RewindFont.caption)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RewindColor.paper)
            } else {
                List {
                    ForEach(listens) { listen in
                        NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                            ListenRowView(
                                listen: listen,
                                timestampStyle: period?.day != nil ? .timeOnly : (period != nil ? .full : .relative)
                            ) { url, title, subtitle in
                                lightboxItem = LightboxItem(url: url, title: title, subtitle: subtitle)
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(RewindColor.paper)
                        .listRowSeparatorTint(RewindColor.subtleRule)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                // Drop the row immediately and keep the scroll position.
                                listens.removeAll { $0.id == listen.id }
                                totalCount = max(totalCount - 1, 0)
                                Task {
                                    await container.deleteListen(listen)
                                    await reload(reset: false)
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .onAppear {
                            if listen.id == listens.last?.id {
                                if listens.count < totalCount {
                                    Task { await loadMore() }
                                } else if !container.isDemoMode && searchText.isEmpty && period == nil && container.syncEngine.hasMoreRemoteHistory {
                                    Task { await loadMoreFromServer() }
                                }
                            }
                        }
                    }

                    if !container.isDemoMode && searchText.isEmpty && period == nil && container.syncEngine.hasMoreRemoteHistory {
                        HStack {
                            Spacer()
                            if isLoadingMore {
                                ProgressView().controlSize(.small)
                            } else {
                                Button("Load older scrobbles") {
                                    Task { await loadMoreFromServer() }
                                }
                                .font(RewindFont.monoLabelBold)
                                .foregroundStyle(RewindColor.accent)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .listRowBackground(RewindColor.paper)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(RewindColor.paper)
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("History")
        .searchable(text: $searchText, prompt: "Filter artist, track, or album…")
        .task(id: "\(searchText)-\(period?.year ?? 0)-\(period?.month ?? 0)-\(period?.day ?? 0)") {
            // Debounce keystrokes so each character doesn't run a COUNT + page query.
            if !searchText.isEmpty {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
            }
            await reloadYears()
            await reload(reset: true)
        }
        .onChange(of: container.syncEngine.libraryRevision) {
            // A background sync must never collapse the list back to page one mid-scroll:
            // refresh in place, keeping everything already loaded.
            Task {
                await reloadYears()
                await reload(reset: false)
            }
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private var summaryText: String {
        var parts = [RewindFormat.scrobbles(totalCount)]
        if let period {
            parts.append("in \(period.description())")
        }
        if !searchText.isEmpty {
            parts.append("matching \"\(searchText)\"")
        }
        return parts.joined(separator: " ")
    }

    private var dateFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Year picker
                    Menu {
                        Button("All years") { period = nil }
                        ForEach(availableYears, id: \.self) { year in
                            Button(String(year)) {
                                let m = period?.month
                                let d = m.flatMap { month in
                                    period?.day.map { min($0, HistoryPeriod.daysIn(year: year, month: month)) }
                                }
                                period = HistoryPeriod(year: year, month: m, day: d)
                            }
                        }
                    } label: {
                        filterPillLabel(
                            title: period.map { String($0.year) } ?? "Year",
                            active: period != nil
                        )
                    }

                    // Month picker
                    Menu {
                        Button("All months") {
                            if let p = period { period = HistoryPeriod(year: p.year, month: nil, day: nil) }
                        }
                        ForEach(Array(monthNames.enumerated()), id: \.offset) { index, name in
                            Button(name) {
                                let year = period?.year ?? Calendar.current.component(.year, from: .now)
                                let month = index + 1
                                let d = period?.day.map { min($0, HistoryPeriod.daysIn(year: year, month: month)) }
                                period = HistoryPeriod(year: year, month: month, day: d)
                            }
                        }
                    } label: {
                        filterPillLabel(
                            title: period?.month.map { monthNames[$0 - 1] } ?? "Month",
                            active: period?.month != nil
                        )
                    }
                    .disabled(period == nil)
                    .opacity(period == nil ? 0.45 : 1)

                    // Day picker
                    if let p = period, let month = p.month {
                        let daysCount = HistoryPeriod.daysIn(year: p.year, month: month)
                        Menu {
                            Button("All days") {
                                period = HistoryPeriod(year: p.year, month: month, day: nil)
                            }
                            ForEach(1...daysCount, id: \.self) { day in
                                Button("\(day)") {
                                    period = HistoryPeriod(year: p.year, month: month, day: day)
                                }
                            }
                        } label: {
                            filterPillLabel(
                                title: p.day.map { "Day \($0)" } ?? "Day",
                                active: p.day != nil
                            )
                        }
                    }

                    // Step controls when a period is active
                    if let p = period {
                        Button {
                            period = p.shifted(by: -1)
                        } label: {
                            Text("← Earlier")
                                .font(RewindFont.monoLabel)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)

                        Button {
                            period = p.shifted(by: 1)
                        } label: {
                            Text("Later →")
                                .font(RewindFont.monoLabel)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(RewindColor.paper)
    }

    private func filterPillLabel(title: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(RewindFont.monoLabelBold)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(active ? Color.white : RewindColor.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .contentShape(.capsule)
        .glassEffect(
            active ? .regular.tint(RewindColor.brand) : .regular,
            in: .capsule
        )
    }

    private func reloadYears() async {
        let thisYear = Calendar.current.component(.year, from: .now)
        let firstDate = try? await container.database.firstPlayedAt()
        let firstYear = firstDate.map { Calendar.current.component(.year, from: $0) } ?? thisYear
        let minYear = min(firstYear, period?.year ?? thisYear)
        availableYears = Array((minYear...thisYear).reversed())
    }

    private func reload(reset: Bool) async {
        do {
            let fetchLimit = reset ? pageSize : max(listens.count, pageSize) + growOnNextReload
            growOnNextReload = 0
            let page = try await container.database.historyPage(
                query: searchText,
                period: period,
                limit: fetchLimit,
                offset: 0
            )
            listens = page.listens
            totalCount = page.total
        } catch {}
    }

    private func loadMore() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await appendNextPage()
    }

    private func appendNextPage() async {
        do {
            let page = try await container.database.historyPage(
                query: searchText,
                period: period,
                limit: pageSize,
                offset: listens.count
            )
            let known = Set(listens.map(\.id))
            listens.append(contentsOf: page.listens.filter { !known.contains($0.id) })
            totalCount = page.total
        } catch {}
    }

    private func loadMoreFromServer() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        // The engine bumps `libraryRevision` when rows land; the in-place reload it triggers
        // picks up one extra page so the newly downloaded scrobbles appear below.
        growOnNextReload = pageSize
        let fetched = await container.syncEngine.loadMoreRemoteHistory(username: container.username)
        if fetched == 0 {
            growOnNextReload = 0
        }
    }
}
