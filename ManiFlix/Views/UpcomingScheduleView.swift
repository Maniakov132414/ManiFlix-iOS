import SwiftUI
import WebKit

enum UpcomingTabBucket: String, CaseIterable, Identifiable {
    case upcoming
    case updating
    case available
    case reminded

    var id: String { rawValue }

    func title(_ uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch self {
        case .upcoming: return isEn ? "Upcoming" : "Sắp chiếu"
        case .updating: return isEn ? "Updating" : "Chờ cập nhật"
        case .available: return isEn ? "Just Added" : "Vừa có bản xem"
        case .reminded: return isEn ? "Reminders" : "Đã đặt nhắc"
        }
    }
}

enum UpcomingTypeFilter: String, CaseIterable, Identifiable {
    case all
    case movie
    case anime
    case series

    var id: String { rawValue }

    func title(_ uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch self {
        case .all: return isEn ? "All" : "Tất cả"
        case .movie: return isEn ? "Movies" : "Chiếu rạp"
        case .anime: return "Anime"
        case .series: return isEn ? "Series" : "Phim bộ"
        }
    }
}

enum UpcomingSortMode: String, CaseIterable, Identifiable {
    case hype
    case soonest

    var id: String { rawValue }

    func title(_ uiLang: String) -> String {
        let isEn = uiLang == "en"
        switch self {
        case .hype: return isEn ? "Popular" : "Đáng chú ý"
        case .soonest: return isEn ? "Soonest" : "Ra mắt sớm nhất"
        }
    }
}

enum UpcomingDateHelper {
    private static let inputFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let viFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM/yyyy"
        return df
    }()

    private static let enFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    static func formattedReleaseDate(_ raw: String?, uiLang: String) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        guard let date = inputFormatter.date(from: trimmed) else {
            return trimmed
        }
        return (uiLang == "en" ? enFormatter : viFormatter).string(from: date)
    }

    static func badge(for item: UpcomingItem, uiLang: String, accentColor: Color) -> (text: String, tint: Color) {
        let isEn = uiLang == "en"
        if item.isAvailable {
            return (isEn ? "Available" : "Có bản xem", Color(hex: "#10B981"))
        }
        // Relative dates from an offline schedule can be several days old.
        var remaining = item.daysUntil
        if let raw = item.releaseDate, raw.count == 10, let date = inputFormatter.date(from: raw) {
            let calendar = Calendar.current
            remaining = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: date).day
        }
        if let days = remaining {
            if days == 0 {
                return (isEn ? "Today" : "Hôm nay", Color(hex: "#F59E0B"))
            }
            if days == 1 {
                return (isEn ? "Tomorrow" : "Ngày mai", Color(hex: "#F59E0B"))
            }
            if days > 1 {
                return (isEn ? "In \(days)d" : "Còn \(days) ngày", accentColor)
            }
        }
        if item.normalizedLifecycle == "updating" {
            return (isEn ? "Updating" : "Chờ cập nhật", Color(hex: "#3B82F6"))
        }
        if let days = remaining, days < 0 {
            return (isEn ? "In theaters" : "Đã ra rạp", Color.gray)
        }
        return (isEn ? "Upcoming" : "Sắp chiếu", accentColor)
    }
}

struct UpcomingPosterCard: View {
    let item: UpcomingItem
    let onSelect: () -> Void

    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var reminderManager = UpcomingReminderManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isReminded = reminderManager.isReminded(id: item.id)
        let badge = UpcomingDateHelper.badge(
            for: item,
            uiLang: prefs.uiLanguage,
            accentColor: prefs.currentAccentColor
        )

        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Button(action: onSelect) {
                    ZStack(alignment: .bottomLeading) {
                        CachedPosterImage(
                            url: item.displayPosterURL,
                            fallbackURL: item.displayBackdropURL,
                            maxPixelSize: 360
                        )
                        .frame(maxWidth: .infinity)
                        .aspectRatio(2.0 / 3.0, contentMode: .fill)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.32), ManiFlixTheme.cardStroke(colorScheme), Color.white.opacity(0.08)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.85
                                )
                        )

                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.55)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                        Text(item.categoryLabel(uiLang: prefs.uiLanguage))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(Color.black.opacity(0.68))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(7)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)

                VStack {
                    HStack(alignment: .top, spacing: 4) {
                        Text(badge.text)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(badge.tint.opacity(0.92))
                            .clipShape(Capsule())

                        Spacer(minLength: 2)

                        Button {
                            reminderManager.toggleReminder(for: item)
                        } label: {
                            Image(systemName: isReminded ? "bell.fill" : "bell")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(isReminded ? ManiFlixTheme.accentInkColor : .white)
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(isReminded ? prefs.currentAccentColor : Color.black.opacity(0.58))
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(isReminded ? 0.35 : 0.25), lineWidth: 0.65)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isReminded ? prefs.tr("Huỷ nhắc lịch", "Remove reminder") : prefs.tr("Nhắc tôi", "Remind me"))
                    }
                    .padding(7)

                    Spacer()
                }
            }

            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(item.localizedPrimaryTitle(prefs.uiLanguage))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .lineLimit(1)

                    if let dateStr = UpcomingDateHelper.formattedReleaseDate(item.releaseDate, uiLang: prefs.uiLanguage) {
                        Text(dateStr)
                            .font(.system(size: 11))
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            .lineLimit(1)
                    } else if let sec = item.localizedSecondaryTitle(prefs.uiLanguage) {
                        Text(sec)
                            .font(.system(size: 11))
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct ScheduleFailure {
    let offline: Bool
    let retryAt: Date?

    init(_ error: Error) {
        let code = (error as? URLError)?.code
        offline = code == .notConnectedToInternet || code == .networkConnectionLost || code == .dataNotAllowed
        retryAt = ManiFlixAPI.retryAfterSeconds(for: error).map { Date().addingTimeInterval(TimeInterval($0)) }
    }

    var isWaiting: Bool { (retryAt?.timeIntervalSinceNow ?? 0) > 0 }
}

private struct ScheduleRetryButton: View {
    let retryAt: Date?
    let retry: () -> Void

    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()

    var body: some View {
        let waiting = (retryAt?.timeIntervalSince(now) ?? 0) > 0
        Button(action: retry) {
            if let retryAt, waiting {
                HStack(spacing: 4) {
                    Text(prefs.tr("Thử lại sau", "Retry in"))
                    Text(retryAt, style: .timer).monospacedDigit()
                }
            } else {
                Text(prefs.tr("Thử lại", "Retry"))
            }
        }
        .disabled(waiting)
        .buttonStyle(.bordered)
        .tint(prefs.currentAccentColor)
        .onChange(of: scenePhase) { phase in
            if phase == .active { now = Date() }
        }
        .task(id: retryAt) {
            guard let retryAt else { return }
            // The timer text updates itself. Wake only to enable the button.
            while retryAt.timeIntervalSinceNow > 0 {
                let delay = min(60, max(0.02, retryAt.timeIntervalSinceNow))
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            now = Date()
        }
    }
}

struct UpcomingScheduleView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var reminderManager = UpcomingReminderManager.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var query = ""
    @State private var selectedTab: UpcomingTabBucket = .upcoming
    @State private var selectedType: UpcomingTypeFilter = .all
    @State private var sortMode: UpcomingSortMode = .hype

    @State private var schedule: UpcomingResponse?
    @State private var isLoading = true
    @State private var failure: ScheduleFailure?
    @State private var activeRequest: UUID?
    @State private var retryID: UUID?
    @State private var selectedItem: UpcomingItem?

    private var upcomingItems: [UpcomingItem] { schedule?.upcoming ?? [] }
    private var updatingItems: [UpcomingItem] { schedule?.updating ?? [] }
    private var availableItems: [UpcomingItem] { schedule?.available ?? [] }

    private var baseItemsForTab: [UpcomingItem] {
        switch selectedTab {
        case .upcoming: return upcomingItems
        case .updating: return updatingItems
        case .available: return availableItems
        case .reminded: return reminderManager.reminders.map(\.asUpcomingItem)
        }
    }

    private var filteredSortedItems: [UpcomingItem] {
        let filtered: [UpcomingItem]
        if selectedType == .all {
            filtered = baseItemsForTab
        } else {
            filtered = baseItemsForTab.filter { $0.normalizedCategory == selectedType.rawValue }
        }

        return filtered.sorted { lhs, rhs in
            if sortMode == .soonest {
                let lDays = lhs.daysUntil ?? Int.max
                let rDays = rhs.daysUntil ?? Int.max
                if lDays != rDays { return lDays < rDays }
                let lDate = lhs.releaseDate ?? "9999-12-31"
                let rDate = rhs.releaseDate ?? "9999-12-31"
                if lDate != rDate { return lDate < rDate }
                return (lhs.hypeScore ?? 0) > (rhs.hypeScore ?? 0)
            } else {
                let lPinned = lhs.pinned == true
                let rPinned = rhs.pinned == true
                if lPinned != rPinned { return lPinned }
                let lHype = lhs.hypeScore ?? 0
                let rHype = rhs.hypeScore ?? 0
                if lHype != rHype { return lHype > rHype }
                return (lhs.daysUntil ?? Int.max) < (rhs.daysUntil ?? Int.max)
            }
        }
    }

    private func countForTab(_ tab: UpcomingTabBucket) -> Int {
        switch tab {
        case .upcoming: return upcomingItems.count
        case .updating: return updatingItems.count
        case .available: return availableItems.count
        case .reminded: return reminderManager.reminders.count
        }
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        ZStack(alignment: .top) {
            ManiFlixTheme.background(scheme: colorScheme)
                .ignoresSafeArea()

            ScrollView {
                if term.isEmpty {
                    scheduleContent
                } else {
                    FilmSearchGrid(query: term, first: .upcoming, width: containerWidth,
                                   schedule: schedule, scheduleLoading: isLoading)
                        .padding(.top, 8)
                        .padding(.bottom, 96)
                }
            }
        }
        .searchable(text: $query, prompt: prefs.tr("Tìm trong lịch chiếu và kho phim", "Search upcoming and available titles"))
        .readContainerWidth($containerWidth)
        .adaptiveSoftScrollEdge()
        .navigationTitle(prefs.tr("Phim sắp tới", "Upcoming"))
        .navigationBarTitleDisplayMode(.large)
        .refreshable {
            guard !isLoading, failure?.isWaiting != true else { return }
            await loadUpcoming(forceRefresh: true)
            if !Task.isCancelled, failure == nil {
                await reminderManager.checkRemindersIfNeeded(force: true)
            }
        }
        .task(id: retryID) {
            await loadUpcoming(forceRefresh: retryID != nil)
        }
        .sheet(item: $selectedItem) { item in
            UpcomingDetailSheet(item: item)
        }
    }

    private var scheduleContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(prefs.tr(
                "Những bộ phim sắp ra rạp và chuẩn bị lên sóng.",
                "What's hitting theaters and coming soon."
            ))
            .font(.subheadline)
            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
            .padding(.horizontal, 16)
            .padding(.top, 2)

            tabPillsBar
            typeAndSortBar

            let titles = filteredSortedItems
            if selectedTab != .reminded, let failure {
                if !isLoading {
                    scheduleError(failure)
                } else if schedule != nil {
                    ProgressView(prefs.tr("Đang cập nhật lịch chiếu…", "Updating schedule…"))
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
            }
            if isLoading && schedule == nil && selectedTab != .reminded {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(prefs.currentAccentColor)
                    Text(prefs.tr("Đang tải lịch chiếu...", "Loading schedule..."))
                        .font(.caption)
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 70)
            } else if titles.isEmpty && (selectedTab == .reminded || failure == nil || !baseItemsForTab.isEmpty) {
                VStack(spacing: 10) {
                    Image(systemName: selectedTab == .reminded ? "bell.slash" : "calendar.badge.clock")
                        .font(.title2)
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    Text(
                        selectedTab == .reminded
                        ? prefs.tr(
                            "Chưa có phim nào được đặt nhắc. Chạm vào biểu tượng chuông trên phim bạn quan tâm để nhận thông báo khi phim có bản xem.",
                            "No reminders yet. Tap the bell on any upcoming title to get notified when it's ready to watch."
                        )
                        : prefs.tr(
                            "Chưa có phim nào phù hợp với bộ lọc hiện tại.",
                            "No titles match the current filter."
                        )
                    )
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.vertical, 64)
            } else if !titles.isEmpty {
                let cols = Array(
                    repeating: GridItem(.flexible(), spacing: 11),
                    count: ManiFlixTheme.adaptiveGridColumnCount(width: containerWidth)
                )
                LazyVGrid(columns: cols, spacing: 16) {
                    ForEach(titles) { item in
                        UpcomingPosterCard(item: item) {
                            Haptics.impact(.light)
                            selectedItem = item
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 96)
    }

    private var tabPillsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(UpcomingTabBucket.allCases) { tab in
                    let isSelected = selectedTab == tab
                    let count = countForTab(tab)
                    Button {
                        guard selectedTab != tab else { return }
                        selectedTab = tab
                        Haptics.impact(.light)
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab.title(prefs.uiLanguage))
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 11, weight: .bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? Color.white.opacity(0.24) : ManiFlixTheme.cardFill(colorScheme))
                                    )
                            }
                        }
                        .foregroundColor(isSelected ? ManiFlixTheme.accentInkColor : ManiFlixTheme.primaryText(colorScheme))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7.5)
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlassCapsule(
                        interactive: true,
                        tint: isSelected ? prefs.currentAccentColor : nil
                    )
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var typeAndSortBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(UpcomingTypeFilter.allCases) { type in
                        let selected = selectedType == type
                        Button {
                            selectedType = type
                            Haptics.impact(.light)
                        } label: {
                            Text(type.title(prefs.uiLanguage))
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundColor(selected ? ManiFlixTheme.accentInkColor : ManiFlixTheme.primaryText(colorScheme))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(selected ? prefs.currentAccentColor.opacity(0.92) : ManiFlixTheme.cardFill(colorScheme))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? prefs.currentAccentColor : ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 16)
            }

            Menu {
                ForEach(UpcomingSortMode.allCases) { mode in
                    Button {
                        sortMode = mode
                        Haptics.impact(.light)
                    } label: {
                        HStack {
                            Text(mode.title(prefs.uiLanguage))
                            if sortMode == mode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(sortMode.title(prefs.uiLanguage))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .adaptiveGlassCapsule(interactive: true)
            }
            .padding(.trailing, 16)
        }
    }

    private func scheduleError(_ failure: ScheduleFailure) -> some View {
        let message = failure.offline
            ? prefs.tr("Mất kết nối mạng.", "You're offline.")
            : prefs.tr("Chưa thể cập nhật lịch chiếu.", "Can’t update the schedule right now.")
        return VStack(spacing: 8) {
            Label(message, systemImage: failure.offline ? "wifi.slash" : "exclamationmark.triangle")
                .font(.subheadline.weight(.medium))
            if schedule != nil {
                Text(prefs.tr("Đang hiển thị lịch đã lưu.", "Showing the saved schedule."))
                    .font(.footnote)
            }
            ScheduleRetryButton(retryAt: failure.retryAt) { retryID = UUID() }
        }
        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, schedule == nil ? 48 : 4)
    }

    @MainActor
    private func loadUpcoming(forceRefresh: Bool) async {
        guard !Task.isCancelled, failure?.isWaiting != true else { return }
        let requestID = UUID()
        activeRequest = requestID
        isLoading = true
        defer {
            if activeRequest == requestID {
                activeRequest = nil
                isLoading = false
            }
        }

        let source = prefs.normalizedBaseURL
        if schedule == nil {
            let stored = await UpcomingScheduleCache.shared.load(source: source)
            guard !Task.isCancelled, activeRequest == requestID, source == prefs.normalizedBaseURL else { return }
            schedule = stored
        }
        do {
            let fresh = try await ManiFlixAPI.shared.fetchUpcoming(forceRefresh: forceRefresh)
            guard !Task.isCancelled, activeRequest == requestID, source == prefs.normalizedBaseURL else { return }
            guard fresh.hasUsableSchedule,
                  await UpcomingScheduleCache.shared.save(fresh, source: source) else { throw URLError(.badServerResponse) }
            guard !Task.isCancelled, activeRequest == requestID, source == prefs.normalizedBaseURL else { return }
            schedule = fresh
            failure = nil
            reminderManager.syncMetadata(from: (fresh.upcoming ?? []) + (fresh.updating ?? []) + (fresh.available ?? []))
        } catch {
            guard !Task.isCancelled, activeRequest == requestID,
                  !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            failure = ScheduleFailure(error)
        }
    }
}

struct UpcomingDetailSheet: View {
    let item: UpcomingItem

    private enum Destination: Identifiable {
        case trailer(UpcomingYouTubeTrailer)
        case genre(String)

        var id: String {
            switch self {
            case .trailer(let video): return "trailer-\(video.ids.joined(separator: ","))"
            case .genre(let label): return "genre-\(label)"
            }
        }
    }

    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var reminderManager = UpcomingReminderManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var detailItem: UpcomingItem?
    @State private var isLoadingDetail = true
    @State private var detailFailure: ScheduleFailure?
    @State private var detailRetry = 0
    @State private var destination: Destination?

    private var activeItem: UpcomingItem {
        detailItem ?? item
    }

    var body: some View {
        navContainer {
            ZStack(alignment: .top) {
                ManiFlixTheme.background(scheme: colorScheme)
                    .ignoresSafeArea()

                AmbientArtworkBackground(
                    url: activeItem.displayBackdropURL ?? activeItem.displayPosterURL,
                    height: 360
                )

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerSection
                        actionButtonsSection
                        genresSection
                        synopsisSection
                    }
                    .padding(.bottom, 40)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(ManiFlixTheme.cardFill(colorScheme)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prefs.tr("Đóng", "Close"))
                }
            }
            .task(id: "\(item.id):\(detailRetry)") {
                await refreshDetail(forceRefresh: detailRetry > 0)
            }
            .sheet(item: $destination) { destination in
                switch destination {
                case .genre(let genre):
                    GenreResultsView(label: genre, slug: nil)
                case .trailer(let video):
                    UpcomingTrailerSheet(video: video, searchURL: trailerSearchURL)
                }
            }
        }
    }

    @ViewBuilder
    private func navContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if #available(iOS 16.0, *) {
            NavigationStack {
                content()
            }
        } else {
            NavigationView {
                content()
            }
            .navigationViewStyle(.stack)
        }
    }

    private var headerSection: some View {
        let badge = UpcomingDateHelper.badge(
            for: activeItem,
            uiLang: prefs.uiLanguage,
            accentColor: prefs.currentAccentColor
        )
        let formattedDate = UpcomingDateHelper.formattedReleaseDate(activeItem.releaseDate, uiLang: prefs.uiLanguage)

        return VStack(spacing: 14) {
            if let backdropURL = activeItem.displayBackdropURL {
                ZStack(alignment: .bottomLeading) {
                    CachedPosterImage(
                        url: backdropURL,
                        fallbackURL: activeItem.displayPosterURL,
                        maxPixelSize: 800
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 190)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, ManiFlixTheme.background(scheme: colorScheme).opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    HStack(alignment: .bottom, spacing: 14) {
                        CachedPosterImage(
                            url: activeItem.displayPosterURL,
                            fallbackURL: activeItem.displayBackdropURL,
                            maxPixelSize: 420
                        )
                        .frame(width: 108, height: 156)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.7)
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(badge.text)
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(badge.tint)
                                    .clipShape(Capsule())

                                Text(activeItem.categoryLabel(uiLang: prefs.uiLanguage))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .adaptiveGlassCapsule(interactive: false)
                            }

                            Text(activeItem.localizedPrimaryTitle(prefs.uiLanguage))
                                .font(.title3.weight(.bold))
                                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                .lineLimit(3)

                            if let sec = activeItem.localizedSecondaryTitle(prefs.uiLanguage) {
                                Text(sec)
                                    .font(.caption)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                    .lineLimit(2)
                            }

                            if let dateStr = formattedDate {
                                HStack(spacing: 5) {
                                    Image(systemName: "calendar")
                                        .font(.caption2)
                                    Text(prefs.tr("Khởi chiếu: \(dateStr)", "Release: \(dateStr)"))
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
                }
            } else {
                VStack(spacing: 12) {
                    CachedPosterImage(
                        url: activeItem.displayPosterURL,
                        maxPixelSize: 420
                    )
                    .frame(width: 146, height: 212)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text(activeItem.localizedPrimaryTitle(prefs.uiLanguage))
                        .font(.title3.weight(.bold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
                .padding(.horizontal, 16)
            }
        }
    }

    private var trailerSources: [UpcomingItem] {
        // A list or reminder may still contain an ID removed by the uploader.
        guard !isLoadingDetail else { return [] }
        guard let detailItem else { return [item] }
        if detailItem.trailerChecked == true { return [detailItem] }
        if item.trailerChecked == true { return [item] }
        return [detailItem, item]
    }

    private var actionButtonsSection: some View {
        let isReminded = reminderManager.isReminded(id: activeItem.id)
        let video = trailerSources.compactMap { UpcomingYouTubeTrailer($0) }.first
        let externalURL = trailerSources.compactMap { source -> URL? in
            guard source.trailerChecked != true, let raw = source.trailerUrl,
                  let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
            return url
        }.first

        return VStack(spacing: 10) {
            if activeItem.isAvailable, let availableSlug = activeItem.cleanAvailableSlug {
                NavigationLink(
                    destination: MovieDetailView(
                        slug: availableSlug,
                        seedMovie: activeItem.asSeedMovie(),
                        seedOverview: activeItem.overview
                    )
                ) {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.subheadline)
                        Text(prefs.tr("Xem phim ngay", "Watch Now"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(ManiFlixTheme.accentInkColor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(prefs.currentAccentColor)
                    )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                Button {
                    reminderManager.toggleReminder(for: activeItem)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: isReminded ? "bell.fill" : "bell")
                            .font(.subheadline.weight(.semibold))
                        Text(isReminded ? prefs.tr("Đã đặt nhắc", "Reminded") : prefs.tr("Nhắc tôi", "Remind me"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundColor(isReminded ? ManiFlixTheme.accentInkColor : ManiFlixTheme.primaryText(colorScheme))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(isReminded ? prefs.currentAccentColor : ManiFlixTheme.cardFill(colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isReminded ? prefs.currentAccentColor : ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.7)
                    )
                }
                .buttonStyle(.plain)

                if let video {
                    Button {
                        Haptics.impact(.light)
                        destination = .trailer(video)
                    } label: {
                        trailerLabel
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlassCard(cornerRadius: 12, interactive: true)
                } else if let url = externalURL {
                    Link(destination: url) {
                        trailerLabel
                    }
                    .buttonStyle(.plain)
                    .adaptiveGlassCard(cornerRadius: 12, interactive: true)
                }
            }

            if video == nil && externalURL == nil && !isLoadingDetail {
                Text(detailFailure != nil
                    ? prefs.tr("Không tải được thông tin trailer.", "Couldn’t load trailer information.")
                    : prefs.tr("Chưa tìm thấy trailer có thể phát.", "No playable trailer found."))
                    .font(.footnote)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                if let detailFailure {
                    ScheduleRetryButton(retryAt: detailFailure.retryAt) { detailRetry += 1 }
                }
                if let url = trailerSearchURL {
                    Link(prefs.tr("Tìm trailer trên YouTube", "Search YouTube for a trailer"), destination: url)
                        .font(.subheadline.weight(.semibold))
                        .tint(prefs.currentAccentColor)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private var trailerLabel: some View {
        Label(prefs.tr("Xem trailer", "Watch trailer"), systemImage: "play.rectangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
    }

    private var trailerSearchURL: URL? {
        var url = URLComponents(string: "https://www.youtube.com/results")
        let title = activeItem.localizedPrimaryTitle(prefs.uiLanguage)
        let year = activeItem.releaseDate?.prefix(4) ?? ""
        url?.queryItems = [URLQueryItem(name: "search_query", value: "\(title) \(year) trailer")]
        return url?.url
    }

    @ViewBuilder
    private var genresSection: some View {
        let fresh = activeItem.genres ?? []
        let genres = fresh.isEmpty ? (item.genres ?? []) : fresh
        if !genres.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(genres, id: \.self) { genre in
                        Button {
                            Haptics.impact(.light)
                            destination = .genre(genre)
                        } label: {
                            Text(genre)
                                .font(.caption.weight(.medium))
                                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .adaptiveGlassCapsule(interactive: true)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(prefs.tr("Xem phim cùng thể loại", "Show movies in this genre"))
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private var synopsisSection: some View {
        let text = (activeItem.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(prefs.tr("Nội dung", "Synopsis"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                if isLoadingDetail {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(prefs.currentAccentColor)
                }
            }

            if !text.isEmpty {
                Text(text)
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !isLoadingDetail {
                Text(prefs.tr("Chưa có mô tả chi tiết cho phim này.", "No synopsis available yet."))
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
            }
        }
        .padding(.horizontal, 16)
    }

    @MainActor
    private func refreshDetail(forceRefresh: Bool) async {
        guard !Task.isCancelled else { return }
        if detailItem?.id != item.id { detailItem = nil }
        isLoadingDetail = true
        defer { if !Task.isCancelled { isLoadingDetail = false } }
        do {
            let response = try await ManiFlixAPI.shared.fetchUpcomingDetail(id: item.id, forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            guard response.ok != false, let fresh = response.item, fresh.id == item.id else {
                throw URLError(.badServerResponse)
            }
            detailFailure = nil
            detailItem = fresh
            reminderManager.syncMetadata(from: [fresh])
        } catch {
            guard !Task.isCancelled, !(error is CancellationError),
                  (error as? URLError)?.code != .cancelled else { return }
            detailFailure = ScheduleFailure(error)
        }
    }
}

private struct UpcomingYouTubeTrailer {
    let ids: [String]

    init?(_ item: UpcomingItem) {
        var candidates = item.trailerKeys ?? []
        if item.trailerChecked != true {
            if let key = item.trailerKey { candidates.append(key) }
            if let key = Self.videoID(from: item.resolvedTrailerURL) { candidates.append(key) }
        }
        // Only these exact IDs are interpolated into the inline player script.
        var unique: [String] = []
        for raw in candidates {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.utf8.count == 11,
                  key.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil,
                  !unique.contains(key) else { continue }
            unique.append(key)
            if unique.count == 5 { break }
        }
        guard !unique.isEmpty else { return nil }
        ids = unique
    }

    func watchURL(at index: Int) -> URL? {
        guard ids.indices.contains(index) else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(ids[index])")
    }

    private static func videoID(from url: URL?) -> String? {
        guard let url, let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/")
        if host == "youtu.be" { return parts.first.map(String.init) }
        guard ["youtube.com", "www.youtube.com", "m.youtube.com", "www.youtube-nocookie.com"].contains(host) else { return nil }
        if parts.count == 2 && ["embed", "shorts", "live"].contains(String(parts[0])) {
            return String(parts[1])
        }
        guard url.path == "/watch" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
    }
}

private struct TrailerPlayback {
    var index = 0
    var failed = false
}

private struct UpcomingTrailerSheet: View {
    let video: UpcomingYouTubeTrailer
    let searchURL: URL?
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss
    @State private var playback = TrailerPlayback()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if playback.failed {
                        Text(prefs.tr("Hiện không thể phát trailer trong ứng dụng.",
                                      "This trailer is unavailable in the app."))
                            .multilineTextAlignment(.center)
                        if let searchURL {
                            Link(prefs.tr("Tìm trailer trên YouTube", "Search YouTube for a trailer"), destination: searchURL)
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        Button(prefs.tr("Thử lại", "Retry")) { playback = TrailerPlayback() }
                            .buttonStyle(.bordered)
                    } else {
                        Color.black
                            .aspectRatio(16.0 / 9.0, contentMode: .fit)
                            .frame(minHeight: 200)
                            .overlay(UpcomingTrailerPlayer(video: video, playback: $playback))
                    }
                    if !playback.failed, let url = video.watchURL(at: playback.index) {
                        Link(destination: url) {
                            Label(prefs.tr("Mở trên YouTube", "Open in YouTube"), systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Trailer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(prefs.tr("Đóng", "Close")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .tint(prefs.currentAccentColor)
    }
}

private struct UpcomingTrailerPlayer: UIViewRepresentable {
    let video: UpcomingYouTubeTrailer
    @Binding var playback: TrailerPlayback

    func makeCoordinator() -> Coordinator { Coordinator(playback: $playback) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(context.coordinator, name: "trailerStatus")
        let view = WKWebView(frame: .zero, configuration: config)
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        // YouTube identifies iOS WebView clients by their bundle ID in the HTTPS referrer.
        let bundleID = Bundle.main.bundleIdentifier?.lowercased() ?? "bond.maniakov.maniflix"
        let origin = "https://\(bundleID)"
        let ids = video.ids.map { "'\($0)'" }.joined(separator: ",")
        let html = """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html,body,#player,#holder{margin:0;width:100%;height:100%;border:0;background:#000}
        #holder{display:grid;place-items:center}
        </style>
        </head><body><div id="holder"><progress></progress></div>
        <script>
        const ids = [\(ids)];
        let current = 0, finished = false;
        let deadline = setTimeout(finish, 12000);
        function report(index, failed) {
          window.webkit.messageHandlers.trailerStatus.postMessage({ index, failed });
        }
        function finish() {
          if (finished) return;
          finished = true;
          clearTimeout(deadline);
          report(-1, true);
        }
        function show(index) {
          if (finished) return;
          current = index;
          const holder = document.getElementById('holder');
          holder.textContent = '';
          const slot = holder.appendChild(document.createElement('div'));
          slot.id = 'player';
          try {
            new YT.Player(slot, {
              videoId: ids[index],
              playerVars: { playsinline: 1, origin: '\(origin)' },
              events: {
                onReady: () => { if (index === current) clearTimeout(deadline); },
                onError: event => {
                  if (finished || current !== index) return;
                  const code = Number(event.data);
                  // Some removed uploads report 150. Never link back to failed IDs.
                  if (code === 153 || index + 1 >= ids.length) return finish();
                  current = index + 1;
                  clearTimeout(deadline);
                  deadline = setTimeout(finish, 12000);
                  report(current, false);
                  event.target.destroy();
                  show(current);
                }
              }
            });
          } catch (_) { finish(); }
        }
        function onYouTubeIframeAPIReady() { show(0); }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="finish()"></script>
        </body></html>
        """
        view.loadHTMLString(html, baseURL: URL(string: origin))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.navigationDelegate = nil
        coordinator.active = false
        view.configuration.userContentController.removeScriptMessageHandler(forName: "trailerStatus")
        view.stopLoading()
        view.pauseAllMediaPlayback()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        @Binding private var playback: TrailerPlayback
        var active = true

        init(playback: Binding<TrailerPlayback>) { _playback = playback }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard active, !playback.failed, message.frameInfo.isMainFrame,
                  let status = message.body as? [String: Any],
                  let index = status["index"] as? Int,
                  let failed = status["failed"] as? Bool else { return }
            playback = TrailerPlayback(index: index, failed: failed)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if active && (error as NSError).code != NSURLErrorCancelled { playback.failed = true }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if active && (error as NSError).code != NSURLErrorCancelled { playback.failed = true }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if active { playback.failed = true }
        }
    }
}
