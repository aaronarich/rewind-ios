import SwiftUI

/// Full offline-cached listening archive with keyset infinite scrolling,
/// spilled-tape cassette pull-to-refresh, and a unified Family-style Date Picker Tray
/// replacing the three cascading dropdown menus.
struct HistoryView: View {
    @Environment(AppContainer.self) private var container
    @State private var searchText: String = ""
    @State private var period: HistoryPeriod? = nil
    @State private var listens: [Listen] = []
    @State private var totalCount: Int = 0
    @State private var availableYears: [Int] = []
    @State private var lightboxItem: LightboxItem?
    @State private var showDateTray = false
    @State private var isLoadingMore = false
    @State private var growOnNextReload = 0
    @State private var hasLoadedOnce = false

    private let pageSize = 50

    var body: some View {
        CassetteRefreshScrollView(
            onRefresh: {
                await container.syncNow()
                await reloadYears()
                await reload(reset: false)
            },
            accentColor: BandPaint.lead.pop
        ) {
            LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                headerControls

                ArchiveSyncBanner(status: container.syncEngine.status)

                if listens.isEmpty {
                    FamilyCard {
                        if !hasLoadedOnce {
                            LoadingBand(label: "Loading history")
                        } else {
                            EmptyBand(
                                title: isFiltered ? "No matching scrobbles" : "No scrobbles yet",
                                message: isFiltered
                                    ? "Try adjusting your search or date filter."
                                    : "Pull down to wind the cassette and sync your archive.",
                                systemImage: "clock.arrow.circlepath"
                            )
                        }
                    }
                } else {
                    historyListCard
                }
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(RewindColor.paper)
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Filter artist, track, or album…")
        .task(id: "\(searchText)-\(period?.year ?? 0)-\(period?.month ?? 0)-\(period?.day ?? 0)") {
            if !searchText.isEmpty {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
            }
            await reloadYears()
            await reload(reset: true)
        }
        .onChange(of: container.syncEngine.libraryRevision) {
            Task {
                await reloadYears()
                await reload(reset: false)
            }
        }
        .onChange(of: container.syncEngine.archiveRevision) {
            Task {
                await reloadYears()
                await reload(reset: false)
            }
        }
        .sheet(isPresented: $showDateTray) {
            HistoryDateTray(
                period: $period,
                availableYears: availableYears
            )
            .band(.lead)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    // MARK: - Unified Date Filter Bar

    private var headerControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FilterPillButton(
                    title: period?.description() ?? "All dates",
                    systemImage: "calendar",
                    showsChevron: true,
                    isActive: period != nil
                ) {
                    showDateTray = true
                }
                .accessibilityLabel("Date filter")
                .accessibilityValue(period?.description() ?? "All dates")

                if let p = period {
                    FilterPillButton(systemImage: "chevron.left") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            period = p.shifted(by: -1)
                        }
                    }
                    .accessibilityLabel("Earlier")

                    FilterPillButton(systemImage: "chevron.right") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            period = p.shifted(by: 1)
                        }
                    }
                    .accessibilityLabel("Later")
                }

                Spacer(minLength: 4)

                if isFiltered {
                    TagButton(title: "Reset", systemImage: "xmark") {
                        searchText = ""
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            period = nil
                        }
                    }
                    .accessibilityLabel("Reset filters")
                }
            }
            .sensoryFeedback(.selection, trigger: period)

            Text(summaryText)
                .font(RewindFont.monoSmall)
                .foregroundStyle(RewindColor.inkMuted)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.28), value: totalCount)
                .padding(.horizontal, 4)
        }
    }

    // MARK: - History Card

    private var historyListCard: some View {
        FamilyCard {
            LazyVStack(spacing: 0) {
                ForEach(Array(listens.enumerated()), id: \.element.id) { index, listen in
                    NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                        ListenRowView(
                            listen: listen,
                            timestampStyle: period?.day != nil ? .timeOnly : (period != nil ? .full : .relative)
                        ) { url, title, subtitle in
                            lightboxItem = LightboxItem(url: url, title: title, subtitle: subtitle)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        NavigationLink(value: LibraryRoute.artist(name: listen.artistName)) {
                            Label("View Artist", systemImage: "person")
                        }
                        if let album = listen.releaseName, !album.isEmpty {
                            NavigationLink(value: LibraryRoute.album(artist: listen.artistName, release: album)) {
                                Label("View Album", systemImage: "square.stack")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            deleteListen(listen)
                        } label: {
                            Label("Delete Scrobble", systemImage: "trash")
                        }
                    }
                    .onAppear {
                        if index == listens.count - 1 {
                            if listens.count < totalCount {
                                Task { await loadMore() }
                            } else if canLoadFromServer {
                                Task { await loadMoreFromServer() }
                            }
                        }
                    }

                    if index < listens.count - 1 {
                        EditorialRule(subtle: true)
                            .padding(.leading, RewindMetrics.cardPadding)
                    }
                }

                if isLoadingMore || canLoadFromServer {
                    EditorialRule(subtle: true)
                    HStack {
                        Spacer()
                        if isLoadingMore {
                            DitherLoader(size: 22)
                        } else {
                            TagButton(title: "Load older scrobbles", systemImage: "arrow.down") {
                                Task { await loadMoreFromServer() }
                            }
                        }
                        Spacer()
                    }
                    .frame(height: 58)
                }
            }
        }
    }

    // MARK: - Helpers & Loading

    private var isFiltered: Bool {
        period != nil || !searchText.isEmpty
    }

    private var canLoadFromServer: Bool {
        !container.isDemoMode && !isFiltered && container.syncEngine.hasMoreRemoteHistory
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

    private func deleteListen(_ listen: Listen) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            listens.removeAll { $0.id == listen.id }
        }
        totalCount = max(totalCount - 1, 0)
        Task {
            await container.deleteListen(listen)
            await reload(reset: false)
        }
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
                offset: 0,
                includeTotal: true
            )
            listens = page.listens
            totalCount = page.total
        } catch {}
        hasLoadedOnce = true
    }

    private func loadMore() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await appendNextPage()
    }

    /// Uses keyset cursor pagination (`before: last`) and skips redundant `SELECT COUNT(*)` queries.
    private func appendNextPage() async {
        guard let last = listens.last else { return }
        do {
            let page = try await container.database.historyPage(
                query: searchText,
                period: period,
                limit: pageSize,
                before: (playedAt: last.playedAt, localID: last.localID),
                includeTotal: false
            )
            let known = Set(listens.map(\.id))
            listens.append(contentsOf: page.listens.filter { !known.contains($0.id) })
        } catch {}
    }

    private func loadMoreFromServer() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        growOnNextReload = pageSize
        let fetched = await container.syncEngine.loadMoreRemoteHistory(username: container.username)
        if fetched == 0 {
            growOnNextReload = 0
        }
    }
}

// MARK: - Unified Family Date Picker Tray

private struct HistoryDateTray: View {
    enum Granularity: String, CaseIterable, Identifiable {
        case year = "Year"
        case month = "Month"
        case day = "Day"

        var id: String { rawValue }
    }

    @Binding var period: HistoryPeriod?
    let availableYears: [Int]

    @Environment(\.dismiss) private var dismiss
    @State private var granularity: Granularity
    @State private var draftYear: Int
    @State private var draftMonth: Int

    private let shortMonths = Calendar.current.shortMonthSymbols
    private let fullMonths = Calendar.current.monthSymbols

    init(period: Binding<HistoryPeriod?>, availableYears: [Int]) {
        _period = period
        self.availableYears = availableYears
        let nowComps = Calendar.current.dateComponents([.year, .month], from: .now)
        let current = period.wrappedValue
        _draftYear = State(initialValue: current?.year ?? nowComps.year ?? 2026)
        _draftMonth = State(initialValue: current?.month ?? nowComps.month ?? 1)
        if current?.day != nil {
            _granularity = State(initialValue: .day)
        } else if current?.month != nil {
            _granularity = State(initialValue: .month)
        } else {
            _granularity = State(initialValue: .year)
        }
    }

    var body: some View {
        FamilyTray(
            title: "Filter by date",
            subtitle: period?.description() ?? "Showing all dates",
            systemImage: "calendar"
        ) {
            VStack(spacing: 14) {
                FamilySegmentedControl(
                    options: Granularity.allCases,
                    selection: $granularity,
                    title: { $0.rawValue },
                    activeFill: RewindColor.primaryAction,
                    activeInk: RewindColor.primaryActionInk
                )

                Group {
                    switch granularity {
                    case .year:
                        yearGrid
                    case .month:
                        monthGrid
                    case .day:
                        dayGrid
                    }
                }
                .transition(.opacity)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: granularity)

                if period != nil {
                    FamilyButton(title: "Show all dates", systemImage: "xmark", variant: .secondary) {
                        period = nil
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var yearGrid: some View {
        let years = availableYears.isEmpty ? [draftYear] : availableYears
        let columns = [GridItem(.adaptive(minimum: 78), spacing: 8)]
        let grid = LazyVGrid(columns: columns, spacing: 8) {
            ForEach(years, id: \.self) { year in
                let isSelected = period?.year == year && period?.month == nil
                Button {
                    draftYear = year
                    period = HistoryPeriod(year: year, month: nil, day: nil)
                    dismiss()
                } label: {
                    Text(String(year))
                        .font(RewindFont.pillLabel)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? RewindColor.primaryActionInk : RewindColor.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(
                            isSelected ? RewindColor.primaryAction : RewindColor.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                .buttonStyle(TactilePressStyle())
                .accessibilityLabel(String(year))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        if years.count > 12 {
            ScrollView { grid }
                .frame(maxHeight: 220)
        } else {
            grid
        }
    }

    private var monthGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        return VStack(spacing: 10) {
            stepperRow(
                label: String(draftYear),
                onPrev: { draftYear -= 1 },
                onNext: { draftYear += 1 }
            )
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(shortMonths.enumerated()), id: \.offset) { index, name in
                    let month = index + 1
                    let isSelected = period?.year == draftYear && period?.month == month && period?.day == nil
                    Button {
                        draftMonth = month
                        period = HistoryPeriod(year: draftYear, month: month, day: nil)
                        dismiss()
                    } label: {
                        Text(name)
                            .font(RewindFont.pillLabel)
                            .foregroundStyle(isSelected ? RewindColor.primaryActionInk : RewindColor.ink)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(
                                isSelected ? RewindColor.primaryAction : RewindColor.surface,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(TactilePressStyle())
                    .accessibilityLabel("\(fullMonths[index]) \(draftYear)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private var dayGrid: some View {
        let daysCount = HistoryPeriod.daysIn(year: draftYear, month: draftMonth)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let monthTitle = "\(fullMonths[max(0, min(11, draftMonth - 1))]) \(draftYear)"
        return VStack(spacing: 10) {
            stepperRow(
                label: monthTitle,
                onPrev: {
                    if draftMonth == 1 {
                        draftMonth = 12
                        draftYear -= 1
                    } else {
                        draftMonth -= 1
                    }
                },
                onNext: {
                    if draftMonth == 12 {
                        draftMonth = 1
                        draftYear += 1
                    } else {
                        draftMonth += 1
                    }
                }
            )
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(1...daysCount, id: \.self) { day in
                    let isSelected = period?.year == draftYear && period?.month == draftMonth && period?.day == day
                    Button {
                        period = HistoryPeriod(year: draftYear, month: draftMonth, day: day)
                        dismiss()
                    } label: {
                        Text("\(day)")
                            .font(RewindFont.monoLabelBold)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? RewindColor.primaryActionInk : RewindColor.ink)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(
                                isSelected ? RewindColor.primaryAction : RewindColor.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(TactilePressStyle())
                    .accessibilityLabel("\(fullMonths[max(0, min(11, draftMonth - 1))]) \(day), \(draftYear)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func stepperRow(label: String, onPrev: @escaping () -> Void, onNext: @escaping () -> Void) -> some View {
        HStack {
            Button(action: onPrev) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RewindColor.ink)
                    .frame(width: 36, height: 36)
                    .background(RewindColor.surface, in: Circle())
                    .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel("Previous")

            Spacer()

            Text(label)
                .font(RewindFont.sectionTitle)
                .monospacedDigit()
                .foregroundStyle(RewindColor.ink)

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(RewindColor.ink)
                    .frame(width: 36, height: 36)
                    .background(RewindColor.surface, in: Circle())
                    .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
            }
            .buttonStyle(TactilePressStyle())
            .accessibilityLabel("Next")
        }
    }
}
