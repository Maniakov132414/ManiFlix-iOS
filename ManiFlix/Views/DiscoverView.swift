import SwiftUI

private enum DiscoverCategoryFilter: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case series = "Phim bộ"
    case single = "Phim lẻ"
    case anime = "Hoạt hình"
    case tvShows = "TV Shows"

    var id: String { rawValue }

    enum Endpoint {
        case latest
        case category(String)
    }

    var endpoint: Endpoint {
        switch self {
        case .all: return .latest
        case .series: return .category("phim-bo")
        case .single: return .category("phim-le")
        case .anime: return .category("hoat-hinh")
        case .tvShows: return .category("tv-shows")
        }
    }
}

// Keep the API slug separate from the visible label. Upcoming titles also use English tags.
private struct DiscoverGenre: Identifiable {
    let id: String
    let vi: String
    let en: String
    let keys: [String]

    init(_ slug: String, _ vi: String, _ en: String, _ aliases: String...) {
        id = slug
        self.vi = vi
        self.en = en
        keys = ([slug, vi, en] + aliases).map(Self.key)
    }

    func title(_ language: String) -> String { language == "en" ? en : vi }

    static func key(_ text: String) -> String {
        text.lowercased()
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: "-")
    }

    static let catalog: [DiscoverGenre] = [
        .init("am-nhac", "Âm nhạc", "Music", "Phim nhạc", "Musical"),
        .init("bi-an", "Bí ẩn", "Mystery"),
        .init("chien-tranh", "Chiến tranh", "War"),
        .init("chinh-kich", "Chính kịch", "Drama"),
        .init("chinh-tri-chien-tranh", "Chính trị và chiến tranh", "War & Politics"),
        .init("co-trang", "Cổ trang", "Period drama"),
        .init("slice-of-life", "Đời thường", "Slice of Life"),
        .init("gia-dinh", "Gia đình", "Family"),
        .init("gia-tuong", "Giả tưởng", "Fantasy", "Giả tượng"),
        .init("giat-gan", "Giật gân", "Thriller", "Gây cấn"),
        .init("hai-huoc", "Hài hước", "Comedy", "Hài"),
        .init("hanh-dong", "Hành động", "Action"),
        .init("hanh-dong-phieu-luu", "Hành động và phiêu lưu", "Action & Adventure"),
        .init("hinh-su", "Hình sự", "Crime", "Tội phạm"),
        .init("hoat-hinh", "Hoạt hình", "Animation", "Anime"),
        .init("hoc-duong", "Học đường", "School"),
        .init("hon-nhan", "Hôn nhân", "Marriage"),
        .init("hu-cau", "Hư cấu", "Fiction"),
        .init("khoa-hoc", "Khoa học", "Science"),
        .init("khoa-hoc-vien-tuong", "Khoa học viễn tưởng", "Science fiction", "Sci-Fi", "SciFi"),
        .init("khoa-hoc-vien-tuong-gia-tuong", "Viễn tưởng và giả tưởng", "Sci-Fi & Fantasy"),
        .init("kiem-hiep", "Kiếm hiệp", "Wuxia", "Võ hiệp"),
        .init("kinh-di", "Kinh dị", "Horror"),
        .init("kinh-dien", "Kinh điển", "Classics"),
        .init("lgbt", "LGBT", "LGBT"),
        .init("lich-su", "Lịch sử", "History", "Historical"),
        .init("mien-tay", "Miền Tây", "Western"),
        .init("phieu-luu", "Phiêu lưu", "Adventure"),
        .init("phim-ngan", "Phim ngắn", "Short films"),
        .init("supernatural", "Siêu nhiên", "Supernatural"),
        .init("tai-lieu", "Tài liệu", "Documentary", "Chủ đề thực tế"),
        .init("tam-ly", "Tâm lý", "Psychological"),
        .init("than-thoai", "Thần thoại", "Mythology"),
        .init("thanh-xuan", "Thanh xuân", "Youth"),
        .init("the-thao", "Thể thao", "Sports", "Sport"),
        .init("thieu-nhi", "Thiếu nhi", "Kids", "Trẻ em", "Children"),
        .init("thuong-truong", "Thương trường", "Business"),
        .init("tieu-thuyet-chuyen-the", "Tiểu thuyết chuyển thể", "Novel adaptations"),
        .init("tinh-ban", "Tình bạn", "Friendship"),
        .init("tinh-cam", "Tình cảm", "Romance", "Lãng mạn", "Lãng mạng"),
        .init("tinh-tiet", "Tình tiết", "Plot-driven"),
        .init("tinh-yeu-ngot-ngao", "Tình yêu ngọt ngào", "Sweet romance"),
        .init("tra-thu", "Trả thù", "Revenge"),
        .init("truyen-hinh-thuc-te", "Truyền hình thực tế", "Reality TV", "Reality"),
        .init("vien-tuong", "Viễn tưởng", "Speculative fiction"),
        .init("vo-thuat", "Võ thuật", "Martial arts"),
        .init("xa-hoi-den", "Xã hội đen", "Gangsters")
    ]

    static func resolve(label: String, slug: String?) -> String {
        let supplied = key(slug ?? "")
        let name = key(label)
        if let match = catalog.first(where: { $0.keys.contains(supplied) })
            ?? catalog.first(where: { $0.keys.contains(name) }) {
            return match.id
        }
        return supplied.isEmpty ? name : supplied
    }
}

struct GenrePickerView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filteredGenres: [DiscoverGenre] {
        let search = DiscoverGenre.key(query)
        let language = prefs.uiLanguage
        return DiscoverGenre.catalog.filter { genre in
            search.isEmpty || genre.keys.contains { $0.contains(search) }
        }.sorted { $0.title(language).localizedStandardCompare($1.title(language)) == .orderedAscending }
    }

    var body: some View {
        NavigationView {
            List {
                let genres = filteredGenres
                if genres.isEmpty {
                    Text(prefs.tr("Không tìm thấy thể loại phù hợp.", "No matching genres."))
                        .foregroundColor(.secondary)
                }
                ForEach(genres) { genre in
                    let title = genre.title(prefs.uiLanguage)
                    NavigationLink(destination: GenreResultsContent(title: title, key: genre.id, isCountry: false)) {
                        Text(title).padding(.vertical, 5)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: prefs.tr("Tìm thể loại", "Search genres"))
            .navigationTitle(prefs.tr("Thể loại", "Genres"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(prefs.tr("Đóng", "Close")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .tint(prefs.currentAccentColor)
    }
}

struct GenreResultsView: View {
    let label: String
    let slug: String?
    var isCountry: Bool = false

    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let countrySlug = DiscoverGenre.key(slug ?? "")
        let key = isCountry ? (countrySlug.isEmpty ? DiscoverGenre.key(label) : countrySlug)
                            : DiscoverGenre.resolve(label: label, slug: slug)
        NavigationView {
            GenreResultsContent(title: label.isEmpty ? key : label, key: key, isCountry: isCountry)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(prefs.tr("Đóng", "Close")) { dismiss() }
                    }
                }
        }
        .navigationViewStyle(.stack)
        .tint(prefs.currentAccentColor)
    }
}

private struct GenreResultsContent: View {
    let title: String
    let key: String
    let isCountry: Bool

    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var width: CGFloat = UIScreen.main.bounds.width
    @State private var movies: [MovieItem] = []
    @State private var scheduled: [UpcomingItem] = []
    @State private var selectedItem: UpcomingItem?
    @State private var nextPage = 1
    @State private var hasMore = true
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        let visible = movies.filter { !appState.isBlocked(slug: $0.slug) }
        let highlights = scheduled.filter { !appState.isBlocked(slug: $0.cleanAvailableSlug ?? $0.id) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 11),
                            count: ManiFlixTheme.adaptiveGridColumnCount(width: width))
        ScrollView {
            VStack(spacing: 16) {
                if !highlights.isEmpty {
                    Text(prefs.tr("Trong lịch phát hành", "On the release calendar"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(visible) { movie in
                        NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                            MoviePosterCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(highlights) { item in
                        UpcomingPosterCard(item: item) { selectedItem = item }
                    }
                }

                if loading {
                    ProgressView().padding()
                } else if failed {
                    Text(prefs.tr("Chưa tải được danh sách phim.", "Couldn’t load titles."))
                    Button(prefs.tr("Thử lại", "Retry")) { Task { await loadPage() } }
                } else if hasMore && nextPage > 1 {
                    Button(prefs.tr("Xem thêm", "Show more")) { Task { await loadPage() } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .adaptiveGlassCard(cornerRadius: 12, interactive: true)
                } else if visible.isEmpty && highlights.isEmpty && !hasMore {
                    Text(prefs.tr("Chưa có phim trong mục này.", "No titles available yet."))
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
        }
        .background(ManiFlixTheme.background(scheme: colorScheme).ignoresSafeArea())
        .readContainerWidth($width)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedItem) { UpcomingDetailSheet(item: $0) }
        .task {
            if nextPage == 1 && !failed { await loadPage() }
        }
    }

    @MainActor
    private func loadPage() async {
        guard !loading, hasMore else { return }
        guard !key.isEmpty else {
            hasMore = false
            return
        }
        loading = true
        failed = false
        defer { loading = false }

        do {
            let api = ManiFlixAPI.shared
            let response: CategoryPageResponse
            if isCountry {
                response = try await api.fetchCountry(slug: key, page: nextPage)
            } else {
                response = try await api.fetchGenre(slug: key, page: nextPage)
            }
            guard !Task.isCancelled else { return }
            let items = response.items ?? []
            // AniList can have schedule entries for tags absent from the playable catalog.
            if nextPage == 1 && items.isEmpty && !isCountry {
                let schedule = try await api.fetchUpcoming()
                guard !Task.isCancelled else { return }
                let entries = (schedule.upcoming ?? []) + (schedule.updating ?? []) + (schedule.available ?? [])
                var seen = Set<String>()
                scheduled = entries.filter { item in
                    (item.genres ?? []).contains { DiscoverGenre.resolve(label: $0, slug: nil) == key }
                        && seen.insert(item.id).inserted
                }
            }

            var known = Set(movies.map(\.slug))
            let fresh = items.filter { known.insert($0.slug).inserted }
            movies.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty && items.count >= 12
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

struct MoviePosterCard: View {
    let movie: MovieItem
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                CachedPosterImage(url: movie.displayPosterURL, fallbackURL: movie.displayThumbURL)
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

                if let badge = movie.quality ?? movie.episode_current, !badge.isEmpty {
                    let is4k = badge.localizedCaseInsensitiveContains("4k") || badge.contains("2160")
                    Text(badge)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(is4k ? Color(red: 0.04, green: 0.05, blue: 0.09) : .white)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            is4k
                                ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FBBF24"), Color(hex: "#D97706")], startPoint: .topLeading, endPoint: .bottomTrailing))
                                : AnyShapeStyle(Color.black.opacity(0.74))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(7)
                }
            }

            HStack(alignment: .center, spacing: 4) {
                Text(movie.localizedPrimaryTitle(prefs.uiLanguage))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .lineLimit(1)

                Spacer(minLength: 2)

                Menu {
                    MovieContextMenuItems(movie: movie)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
            }

            if let year = movie.year?.value, year > 0 {
                Text("\(String(year)) • \(movie.lang ?? "Vietsub")")
                    .font(.system(size: 11))
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .lineLimit(1)
            }
        }
        .movieCardContextMenu(movie)
    }
}

struct DiscoverView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var seasonal = SeasonalThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var heroMovies: [MovieItem] = []
    @State private var seriesMovies: [MovieItem] = []
    @State private var singleMovies: [MovieItem] = []
    @State private var animeMovies: [MovieItem] = []
    @State private var filteredMovies: [MovieItem] = []
    @State private var selectedCategory: DiscoverCategoryFilter = .all
    @State private var currentPage: Int = 1
    @State private var hasMorePages: Bool = true
    @State private var isLoadingFilter: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var heroSelection: Int = 0
    @State private var isLoading = true
    @State private var errorMsg: String?
    @State private var showAccountSheet = false
    @State private var showGenrePicker = false
    @State private var isSeasonalExpanded = false
    @State private var upcomingHighlights: [UpcomingItem] = []
    @State private var selectedUpcomingItem: UpcomingItem?

    private var visibleHero: [MovieItem] {
        heroMovies.filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var visibleFiltered: [MovieItem] {
        filteredMovies.filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var visibleSeries: [MovieItem] {
        (seriesMovies.isEmpty ? Array(heroMovies.prefix(12)) : seriesMovies).filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var visibleSingle: [MovieItem] {
        (singleMovies.isEmpty ? Array(heroMovies.dropFirst(4).prefix(12)) : singleMovies).filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var visibleAnime: [MovieItem] {
        animeMovies.filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var visibleSeasonalMovies: [MovieItem] {
        seasonal.movies.filter { !appState.isBlocked(slug: $0.slug) }
    }
    private var shouldShowSeasonal: Bool {
        prefs.seasonalThemeEnabled && seasonal.hasActiveSeason
    }
    private var isChristmasThemeActive: Bool {
        prefs.seasonalThemeEnabled && seasonal.activeSeason.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "christmas"
    }

    private var currentAmbientURL: URL? {
        let featured = Array(visibleHero.prefix(5))
        let movie = featured[safe: heroSelection] ?? featured.first
        return movie?.displayThumbURL ?? movie?.displayPosterURL
    }

    private var heroPixelSize: CGFloat {
        horizontalSizeClass == .regular ? 1920 : 1440
    }

    private var heroCardHeight: CGFloat {
        horizontalSizeClass == .regular ? 346 : 294
    }

    private var heroTabHeight: CGFloat {
        horizontalSizeClass == .regular ? 348 : 296
    }

    private var railCardWidth: CGFloat {
        horizontalSizeClass == .regular ? 136 : 118
    }

    var body: some View {
        ZStack(alignment: .top) {
            ManiFlixTheme.background(scheme: colorScheme)
                .ignoresSafeArea()

            ZStack {
                AmbientArtworkBackground(url: currentAmbientURL, height: 390)
                    .id(currentAmbientURL)
                    .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.65), value: currentAmbientURL)
            .allowsHitTesting(false)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    if let err = errorMsg, heroMovies.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.slash")
                                .font(.title2)
                                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            Text(err)
                                .font(.subheadline)
                                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                .multilineTextAlignment(.center)
                            Button("Thử lại") {
                                Task { await loadAll() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(prefs.currentAccentColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 80)
                    } else {
                        categoryChipsBar

                        if selectedCategory == .all {
                            if !visibleHero.isEmpty {
                                let featured = Array(visibleHero.prefix(5))
                                let bannerURLs = featured.compactMap { $0.displayThumbURL ?? $0.displayPosterURL }
                                VStack(spacing: 10) {
                                    ZStack {
                                        featuredBanner(featured)
                                            .task(id: bannerURLs) {
                                                await CachedPosterImage.preloadBanners(bannerURLs, maxPixelSize: heroPixelSize)
                                            }

                                        if featured.count > 1 {
                                            HStack {
                                                Button {
                                                    Haptics.impact(.light)
                                                    withAnimation(.easeInOut(duration: 0.28)) {
                                                        heroSelection = (heroSelection - 1 + featured.count) % featured.count
                                                    }
                                                } label: {
                                                    Image(systemName: "chevron.left")
                                                        .font(.system(size: 13, weight: .bold))
                                                        .foregroundColor(.white)
                                                        .frame(width: 32, height: 32)
                                                        .background(
                                                            Circle()
                                                                .fill(Color.black.opacity(0.42))
                                                                .background(Circle().fill(.ultraThinMaterial))
                                                        )
                                                        .overlay(
                                                            Circle()
                                                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Slide trước")

                                                Spacer()

                                                Button {
                                                    Haptics.impact(.light)
                                                    withAnimation(.easeInOut(duration: 0.28)) {
                                                        heroSelection = (heroSelection + 1) % featured.count
                                                    }
                                                } label: {
                                                    Image(systemName: "chevron.right")
                                                        .font(.system(size: 13, weight: .bold))
                                                        .foregroundColor(.white)
                                                        .frame(width: 32, height: 32)
                                                        .background(
                                                            Circle()
                                                                .fill(Color.black.opacity(0.42))
                                                                .background(Circle().fill(.ultraThinMaterial))
                                                        )
                                                        .overlay(
                                                            Circle()
                                                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Slide tiếp theo")
                                            }
                                            .padding(.horizontal, 26)
                                            .padding(.bottom, 26)
                                        }
                                    }

                                    if featured.count > 1 {
                                        HStack(spacing: 6) {
                                            ForEach(0..<featured.count, id: \.self) { idx in
                                                Button {
                                                    withAnimation(.easeInOut(duration: 0.22)) {
                                                        heroSelection = idx
                                                    }
                                                } label: {
                                                    Capsule()
                                                        .fill(idx == heroSelection ? prefs.currentAccentColor : ManiFlixTheme.secondaryText(colorScheme).opacity(0.36))
                                                        .frame(width: idx == heroSelection ? 18 : 6, height: 6)
                                                        .animation(.easeInOut(duration: 0.2), value: heroSelection)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                }
                            } else if isLoading {
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(ManiFlixTheme.cardFill(colorScheme))
                                    .frame(height: heroCardHeight)
                                    .padding(.horizontal, 16)
                            }

                            if shouldShowSeasonal {
                                seasonalGreetingBanner
                            }

                            if !appState.visibleHistory.isEmpty {
                                continueWatchingRail
                            }

                            if shouldShowSeasonal && !visibleSeasonalMovies.isEmpty {
                                DiscoverMovieLoopRail(
                                    title: seasonal.localizedSeasonTitle(uiLanguage: prefs.uiLanguage),
                                    items: visibleSeasonalMovies,
                                    railCardWidth: railCardWidth,
                                    containerWidth: containerWidth,
                                    supportsGridExpand: true,
                                    isExpanded: $isSeasonalExpanded,
                                    accentColor: seasonal.seasonTintColor
                                )
                            }

                            if !upcomingHighlights.isEmpty {
                                upcomingRail
                            }

                            DiscoverMovieLoopRail(
                                title: "Phim bộ mới",
                                items: visibleSeries,
                                railCardWidth: railCardWidth,
                                containerWidth: containerWidth,
                                accentColor: prefs.currentAccentColor
                            )
                            DiscoverMovieLoopRail(
                                title: "Phim lẻ tuyển chọn",
                                items: visibleSingle,
                                railCardWidth: railCardWidth,
                                containerWidth: containerWidth,
                                accentColor: prefs.currentAccentColor
                            )
                            DiscoverMovieLoopRail(
                                title: "Hoạt hình & Anime",
                                items: visibleAnime,
                                railCardWidth: railCardWidth,
                                containerWidth: containerWidth,
                                accentColor: prefs.currentAccentColor
                            )

                            gridSection(title: "Mới cập nhật", items: visibleHero)
                        } else {
                            if isLoadingFilter && visibleFiltered.isEmpty {
                                ProgressView()
                                    .tint(prefs.currentAccentColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 60)
                            } else {
                                gridSection(title: selectedCategory.rawValue, items: visibleFiltered)
                            }
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 92)
            }

            if shouldShowSeasonal {
                SeasonalFallingParticlesOverlay(season: seasonal.activeSeason)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .readContainerWidth($containerWidth)
        .adaptiveSoftScrollEdge()
        .navigationTitle("Trang chủ")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 4) {
                    NavigationLink(destination: ManiFlixMusicView()) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prefs.tr("Nghe nhạc", "Music"))

                    NavigationLink(destination: UpcomingScheduleView()) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .frame(width: 34, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(prefs.tr("Phim sắp tới", "Upcoming"))

                    Button {
                        showAccountSheet = true
                        Haptics.impact(.light)
                    } label: {
                        Image(systemName: appState.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle")
                            .font(.system(size: 19))
                            .foregroundColor(appState.isLoggedIn ? prefs.currentAccentColor : ManiFlixTheme.primaryText(colorScheme))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sheet(isPresented: $showGenrePicker) {
            GenrePickerView()
        }
        .sheet(isPresented: $showAccountSheet) {
            AuthSheetView()
        }
        .sheet(item: $selectedUpcomingItem) { item in
            UpcomingDetailSheet(item: item)
        }
        .refreshable {
            if selectedCategory == .all {
                async let catalogTask: Void = loadAll(forceRefresh: true)
                async let seasonalTask: Void = seasonal.syncIfNeeded(force: true)
                _ = await (catalogTask, seasonalTask)
            } else {
                await loadCategoryFeed(for: selectedCategory, reset: true)
            }
        }
        .task {
            if heroMovies.isEmpty {
                await loadAll(forceRefresh: false)
            }
        }
    }

    private var categoryChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DiscoverCategoryFilter.allCases) { cat in
                    let isSelected = selectedCategory == cat
                    Button {
                        guard selectedCategory != cat else { return }
                        selectedCategory = cat
                        Haptics.impact(.light)
                        Task {
                            if cat == .all {
                                currentPage = max(1, (heroMovies.count + 23) / 24)
                                hasMorePages = true
                            } else {
                                await loadCategoryFeed(for: cat, reset: true)
                            }
                        }
                    } label: {
                        Text(cat.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .foregroundColor(isSelected ? .white : ManiFlixTheme.primaryText(colorScheme))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                    }
                    .adaptiveGlassCapsule(
                        interactive: true,
                        tint: isSelected ? prefs.currentAccentColor : nil
                    )

                    if cat == .all {
                        Button {
                            Haptics.impact(.light)
                            showGenrePicker = true
                        } label: {
                            HStack(spacing: 5) {
                                Text(prefs.tr("Thể loại", "Genres"))
                                Image(systemName: "chevron.down").font(.caption2.bold())
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                        }
                        .adaptiveGlassCapsule(interactive: true)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func featuredBanner(_ films: [MovieItem]) -> some View {
        let index = min(heroSelection, films.count - 1)
        let film = films[index]
        return ZStack {
            heroCard(for: film, slotIndex: index)
                .id(film.slug)
                .transition(.opacity)
        }
        .frame(height: heroTabHeight)
        .animation(.easeInOut(duration: 0.38), value: film.slug)
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { gesture in
            let dx = gesture.translation.width
            guard abs(dx) > 42, abs(dx) > 1.3 * abs(gesture.translation.height) else { return }
            heroSelection = (index + (dx < 0 ? 1 : films.count - 1)) % films.count
        })
        .task(id: film.slug) {
            guard films.count > 1 else { return }
            do { try await Task.sleep(nanoseconds: 7_000_000_000) } catch { return }
            guard !Task.isCancelled, heroSelection == index else { return }
            heroSelection = (index + 1) % films.count
        }
    }

    private func heroCard(for movie: MovieItem, slotIndex: Int) -> some View {
        let isSaved = appState.isFavorite(slug: movie.slug)
        let yearText = (movie.year?.value ?? 0) > 0 ? String(movie.year!.value) : "2026"

        return ZStack(alignment: .bottomLeading) {
            NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                ZStack(alignment: .bottomLeading) {
                    CachedPosterImage(
                        url: movie.displayThumbURL ?? movie.displayPosterURL,
                        fallbackURL: movie.displayPosterURL,
                        maxPixelSize: heroPixelSize
                    )
                        .frame(maxWidth: .infinity)
                        .frame(height: heroCardHeight)
                        .clipped()

                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.12),
                            .init(color: Color.black.opacity(0.45), location: 0.52),
                            .init(color: Color.black.opacity(0.94), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    if let q = movie.quality, !q.isEmpty {
                        let is4k = q.localizedCaseInsensitiveContains("4k") || q.contains("2160")
                        Text(is4k ? "4K Ultra HD" : q)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(is4k ? Color(red: 0.04, green: 0.05, blue: 0.09) : ManiFlixTheme.accentInkColor)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .background(
                                is4k
                                    ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FBBF24"), Color(hex: "#D97706")], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(prefs.currentAccentColor.opacity(0.92))
                            )
                            .clipShape(Capsule())
                    }
                    if let lang = movie.lang, !lang.isEmpty {
                        Text(lang)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(red: 0.43, green: 0.91, blue: 0.72))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.06, green: 0.73, blue: 0.51).opacity(0.22))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color(red: 0.20, green: 0.83, blue: 0.60).opacity(0.45), lineWidth: 0.6))
                    }
                    Text(yearText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(white: 0.92))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.15))
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.6))
                }

                Text(movie.localizedPrimaryTitle(prefs.uiLanguage))
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(2)

                if let sec = movie.localizedSecondaryTitle(prefs.uiLanguage), !sec.isEmpty {
                    Text(sec)
                        .font(.caption)
                        .foregroundColor(Color(white: 0.72))
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    Button {
                        Haptics.impact(.medium)
                        Task { await appState.quickWatch(slug: movie.slug) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.caption.weight(.bold))
                            Text("Xem ngay")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundColor(ManiFlixTheme.accentInkColor)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(prefs.currentAccentColor)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        Haptics.impact(.light)
                        Task { await appState.toggleFavoriteItem(movie) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isSaved ? "checkmark" : "plus")
                                .font(.caption.weight(.semibold))
                            Text(isSaved ? "Đã lưu" : "Tủ phim")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(16)
            .allowsHitTesting(true)
        }
        .frame(height: heroCardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .top) {
            if isChristmasThemeActive {
                SeasonalSnowCapOverlay(
                    seedKey: "hero-\(slotIndex)-\(movie.slug)",
                    cornerRadius: 16,
                    capHeight: 13,
                    icicleMaxLength: 22
                )
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
        )
        .padding(.horizontal, 16)
        .movieCardContextMenu(movie)
    }

    private var seasonalGreetingBanner: some View {
        let tint = seasonal.seasonTintColor
        return HStack(spacing: 12) {
            Group {
                if let iconURL = seasonal.headerIconURL {
                    CachedPosterImage(url: iconURL, contentMode: .fill, maxPixelSize: 160)
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tint.opacity(0.20))
                        Image(systemName: seasonal.seasonSymbolName)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(tint)
                    }
                    .frame(width: 42, height: 42)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(tint.opacity(0.35), lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Image(systemName: seasonal.seasonSymbolName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(tint)
                    Text(seasonal.localizedSeasonTitle(uiLanguage: prefs.uiLanguage))
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .lineLimit(1)
                }

                Text(seasonal.localizedGreetingText(uiLanguage: prefs.uiLanguage))
                    .font(.caption)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            if !visibleSeasonalMovies.isEmpty {
                Text("\(visibleSeasonalMovies.count) phim")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.14))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .padding(.top, isChristmasThemeActive ? 4 : 0)
        .adaptiveGlassCard(cornerRadius: 15, interactive: false, tint: tint)
        .overlay(alignment: .top) {
            if isChristmasThemeActive {
                SeasonalSnowCapOverlay(
                    seedKey: "seasonal-greeting-banner",
                    cornerRadius: 15,
                    capHeight: 8.5,
                    icicleMaxLength: 12
                )
            }
        }
        .padding(.horizontal, 16)
    }

    private var upcomingRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(prefs.tr("Phim sắp tới", "Upcoming"))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .lineLimit(1)

                Spacer(minLength: 6)

                NavigationLink(destination: UpcomingScheduleView()) {
                    HStack(spacing: 4) {
                        Text(prefs.tr("Xem tất cả", "See all"))
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(prefs.currentAccentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(prefs.currentAccentColor.opacity(0.14))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 11) {
                    ForEach(Array(upcomingHighlights.enumerated()), id: \.element.id) { idx, item in
                        UpcomingPosterCard(item: item) {
                            Haptics.impact(.light)
                            selectedUpcomingItem = item
                        }
                        .frame(width: railCardWidth)
                        .padding(.leading, idx == 0 ? 16 : 0)
                        .padding(.trailing, idx == upcomingHighlights.count - 1 ? 16 : 0)
                    }
                }
            }
        }
    }

    private func loadUpcomingHighlights(forceRefresh: Bool = false) async {
        let source = prefs.normalizedBaseURL
        if upcomingHighlights.isEmpty, let saved = await UpcomingScheduleCache.shared.load(source: source),
           !Task.isCancelled, source == prefs.normalizedBaseURL {
            applyUpcomingHighlights(saved)
        }
        guard !Task.isCancelled, source == prefs.normalizedBaseURL,
              let res = try? await ManiFlixAPI.shared.fetchUpcoming(forceRefresh: forceRefresh),
              !Task.isCancelled, source == prefs.normalizedBaseURL, res.hasUsableSchedule else { return }
        guard await UpcomingScheduleCache.shared.save(res, source: source),
              !Task.isCancelled, source == prefs.normalizedBaseURL else { return }
        UpcomingReminderManager.shared.syncMetadata(from: (res.upcoming ?? []) + (res.updating ?? []) + (res.available ?? []))
        applyUpcomingHighlights(res)
    }

    private func applyUpcomingHighlights(_ res: UpcomingResponse) {
        let upcoming = res.upcoming ?? []
        let updating = res.updating ?? []
        let available = res.available ?? []
        let prioritized = (upcoming + updating + Array(available.prefix(4)))
            .sorted { lhs, rhs in
                let lp = lhs.pinned == true
                let rp = rhs.pinned == true
                if lp != rp { return lp }
                return (lhs.hypeScore ?? 0) > (rhs.hypeScore ?? 0)
            }
        var seen = Set<String>()
        var unique: [UpcomingItem] = []
        for item in prioritized where seen.insert(item.id).inserted {
            unique.append(item)
            if unique.count >= 14 { break }
        }
        upcomingHighlights = unique
    }

    private var continueWatchingRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Xem tiếp")
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(appState.visibleHistory.prefix(10)) { item in
                        let cardItem = MovieItem(
                            _id: nil,
                            name: item.name ?? item.slug,
                            slug: item.slug,
                            origin_name: nil,
                            poster_url: item.poster,
                            thumb_url: item.poster,
                            year: nil,
                            type: nil,
                            quality: nil,
                            lang: nil,
                            episode_current: item.episodeName,
                            time: nil,
                            category: nil,
                            country: nil
                        )
                        NavigationLink(destination: MovieDetailView(slug: item.slug, seedMovie: cardItem)) {
                            VStack(alignment: .leading, spacing: 5) {
                                ZStack(alignment: .bottom) {
                                    CachedPosterImage(url: item.displayPosterURL, maxPixelSize: 320)
                                        .frame(width: 158, height: 94)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.5)
                                        )

                                    ProgressView(value: item.progressRatio)
                                        .tint(prefs.currentAccentColor)
                                        .padding(6)
                                }

                                HStack(alignment: .center, spacing: 4) {
                                    Text(item.name ?? item.slug)
                                        .font(.caption.weight(.medium))
                                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Menu {
                                        MovieContextMenuItems(movie: cardItem)
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                            .frame(width: 22, height: 20)
                                            .contentShape(Rectangle())
                                    }
                                }

                                Text(item.episodeName ?? "Xem tiếp")
                                    .font(.caption2)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                    .lineLimit(1)
                            }
                            .frame(width: 158)
                        }
                        .buttonStyle(.plain)
                        .movieCardContextMenu(cardItem)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func gridSection(title: String, items: [MovieItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .padding(.horizontal, 16)

            if items.isEmpty && !isLoading && !isLoadingFilter {
                Text("Chưa có phim nào trong danh mục này.")
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 20)
            } else {
                let cols = Array(
                    repeating: GridItem(.flexible(), spacing: 11),
                    count: ManiFlixTheme.adaptiveGridColumnCount(width: containerWidth)
                )
                LazyVGrid(columns: cols, spacing: 16) {
                    ForEach(items) { movie in
                        NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                            MoviePosterCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                if hasMorePages && !items.isEmpty {
                    Button {
                        Task { await loadMoreCurrentFeed() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingMore {
                                ProgressView()
                                    .scaleEffect(0.85)
                                    .tint(prefs.currentAccentColor)
                            } else {
                                Image(systemName: "arrow.down.circle")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(isLoadingMore ? "Đang tải thêm..." : "Xem thêm")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                    }
                    .adaptiveGlassCard(cornerRadius: 12, interactive: true)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .disabled(isLoadingMore)
                }
            }
        }
    }

    private func loadAll(forceRefresh: Bool = false) async {
        async let highlights: Void = loadUpcomingHighlights(forceRefresh: forceRefresh)
        await loadCatalog(forceRefresh: forceRefresh)
        _ = await highlights
    }

    private func loadCatalog(forceRefresh: Bool) async {
        isLoading = true
        defer { isLoading = false }
        errorMsg = nil
        let source = prefs.normalizedBaseURL
        if heroMovies.isEmpty, let cached = await DiscoverCatalogCache.shared.load(source: source), !Task.isCancelled {
            applyCatalog(cached)
        }
        do {
            let boot = try await appState.fetchBootstrapDiscover(forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            let catalog = DiscoverCatalogCache.Catalog(
                latest: boot.heroMovies ?? [],
                series: boot.seriesMovies ?? [],
                single: boot.singleMovies ?? [],
                anime: boot.animeMovies ?? []
            )
            if heroMovies.isEmpty || !catalog.latest.isEmpty {
                applyCatalog(catalog)
                await DiscoverCatalogCache.shared.save(catalog, source: source)
            }
        } catch {
            if !Task.isCancelled { errorMsg = error.localizedDescription }
        }
    }

    private func applyCatalog(_ catalog: DiscoverCatalogCache.Catalog) {
        heroMovies = catalog.latest
        seriesMovies = catalog.series
        singleMovies = catalog.single
        animeMovies = catalog.anime
        if selectedCategory == .all {
            currentPage = 1
            hasMorePages = catalog.latest.count >= 12
        }
        if heroSelection >= min(5, visibleHero.count) { heroSelection = 0 }
    }

    private func loadCategoryFeed(for category: DiscoverCategoryFilter, reset: Bool) async {
        let targetPage = reset ? 1 : (currentPage + 1)
        if reset {
            isLoadingFilter = true
            filteredMovies = []
            hasMorePages = true
            currentPage = 1
        } else {
            isLoadingMore = true
        }

        defer {
            isLoadingFilter = false
            isLoadingMore = false
        }

        do {
            let newItems: [MovieItem]
            switch category.endpoint {
            case .latest:
                let res = try await ManiFlixAPI.shared.fetchMovies(page: targetPage)
                newItems = res.items ?? []
            case .category(let type):
                let res = try await ManiFlixAPI.shared.fetchCategory(type: type, page: targetPage)
                newItems = res.items ?? []
            }

            if selectedCategory != category { return }

            if reset {
                filteredMovies = newItems
                currentPage = 1
            } else {
                let existing = Set(filteredMovies.map(\.slug))
                let unique = newItems.filter { !existing.contains($0.slug) }
                filteredMovies.append(contentsOf: unique)
                currentPage = targetPage
            }
            hasMorePages = newItems.count >= 12
        } catch {
            if reset { filteredMovies = [] }
            hasMorePages = false
        }
    }

    private func loadMoreCurrentFeed() async {
        guard !isLoadingMore else { return }
        if selectedCategory == .all {
            guard !isLoading else { return }
            isLoadingMore = true
            defer { isLoadingMore = false }
            let nextPage = currentPage + 1
            do {
                let res = try await ManiFlixAPI.shared.fetchMovies(page: nextPage)
                let newItems = res.items ?? []
                let existing = Set(heroMovies.map(\.slug))
                let unique = newItems.filter { !existing.contains($0.slug) }
                heroMovies.append(contentsOf: unique)
                currentPage = nextPage
                if let pag = res.pagination, let cur = pag.currentPage, let tot = pag.totalPages {
                    hasMorePages = cur < tot
                } else {
                    hasMorePages = !newItems.isEmpty
                }
            } catch {
                hasMorePages = false
            }
        } else {
            await loadCategoryFeed(for: selectedCategory, reset: false)
        }
    }
}

private struct RailScrollOffsetPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct DiscoverMovieLoopRail: View {
    let title: String
    let items: [MovieItem]
    let railCardWidth: CGFloat
    let containerWidth: CGFloat
    var supportsGridExpand: Bool = false
    @Binding var isExpanded: Bool
    let accentColor: Color

    @Environment(\.colorScheme) private var colorScheme
    @State private var scrolledX: CGFloat = 0
    @State private var coordinateSpaceName = UUID().uuidString

    init(
        title: String,
        items: [MovieItem],
        railCardWidth: CGFloat,
        containerWidth: CGFloat,
        supportsGridExpand: Bool = false,
        isExpanded: Binding<Bool> = .constant(false),
        accentColor: Color
    ) {
        self.title = title
        self.items = items
        self.railCardWidth = railCardWidth
        self.containerWidth = containerWidth
        self.supportsGridExpand = supportsGridExpand
        self._isExpanded = isExpanded
        self.accentColor = accentColor
    }

    private var cardStride: CGFloat {
        railCardWidth + 11
    }

    private var totalContentWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return CGFloat(items.count) * railCardWidth + CGFloat(max(0, items.count - 1)) * 11 + 32
    }

    private var maxScrollX: CGFloat {
        max(0, totalContentWidth - containerWidth)
    }

    private var isScrollable: Bool {
        maxScrollX > 8
    }

    private var stepCount: Int {
        let visibleCards = max(1, Int(floor((containerWidth - 32 + 11) / cardStride)))
        return max(1, visibleCards)
    }

    var body: some View {
        if !items.isEmpty {
            ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        if supportsGridExpand && items.count > 1 {
                            Button {
                                Haptics.impact(.light)
                                withAnimation(.easeInOut(duration: 0.24)) {
                                    isExpanded.toggle()
                                    if !isExpanded {
                                        scrolledX = 0
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(isExpanded ? "Thu gọn 1 hàng" : "Xem tất cả")
                                        .font(.caption.weight(.semibold))
                                    Image(systemName: isExpanded ? "rectangle.compress.vertical" : "square.grid.2x2")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .foregroundColor(accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(accentColor.opacity(0.14))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if !(supportsGridExpand && isExpanded) && isScrollable {
                            HStack(spacing: 6) {
                                railArrowButton(systemName: "chevron.left", label: "Phim trước") {
                                    stepBackward(proxy: proxy)
                                }
                                railArrowButton(systemName: "chevron.right", label: "Phim tiếp theo") {
                                    stepForward(proxy: proxy)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    if supportsGridExpand && isExpanded {
                        let cols = Array(
                            repeating: GridItem(.flexible(), spacing: 11),
                            count: ManiFlixTheme.adaptiveGridColumnCount(width: containerWidth)
                        )
                        LazyVGrid(columns: cols, spacing: 16) {
                            ForEach(items) { movie in
                                NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                                    MoviePosterCard(movie: movie)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 11) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { idx, movie in
                                    NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                                        MoviePosterCard(movie: movie)
                                            .frame(width: railCardWidth)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, idx == 0 ? 16 : 0)
                                    .padding(.trailing, idx == items.count - 1 ? 16 : 0)
                                    .id(movie.id)
                                }
                            }
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: RailScrollOffsetPreferenceKey.self,
                                        value: geo.frame(in: .named(coordinateSpaceName)).minX
                                    )
                                }
                            )
                        }
                        .coordinateSpace(name: coordinateSpaceName)
                        .onPreferenceChange(RailScrollOffsetPreferenceKey.self) { minX in
                            scrolledX = max(0, -minX)
                        }
                    }
                }
            }
        }
    }

    private func railArrowButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(ManiFlixTheme.cardFill(colorScheme))
                        .background(Circle().fill(.ultraThinMaterial))
                )
                .overlay(
                    Circle()
                        .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func stepForward(proxy: ScrollViewProxy) {
        guard !items.isEmpty else { return }
        Haptics.impact(.light)
        let atEnd = scrolledX >= maxScrollX - 10
        if atEnd {
            withAnimation(.easeInOut(duration: 0.36)) {
                proxy.scrollTo(items[0].id, anchor: .leading)
            }
        } else {
            let currentIdx = max(0, min(items.count - 1, Int(floor((scrolledX + 8) / cardStride))))
            let targetIdx = min(items.count - 1, currentIdx + stepCount)
            withAnimation(.easeInOut(duration: 0.32)) {
                if targetIdx == items.count - 1 {
                    proxy.scrollTo(items[targetIdx].id, anchor: .trailing)
                } else {
                    proxy.scrollTo(items[targetIdx].id, anchor: .leading)
                }
            }
        }
    }

    private func stepBackward(proxy: ScrollViewProxy) {
        guard !items.isEmpty else { return }
        Haptics.impact(.light)
        let atStart = scrolledX <= 10
        if atStart {
            withAnimation(.easeInOut(duration: 0.36)) {
                proxy.scrollTo(items[items.count - 1].id, anchor: .trailing)
            }
        } else {
            let currentIdx = max(0, min(items.count - 1, Int(ceil((scrolledX - 8) / cardStride))))
            let targetIdx = max(0, currentIdx - stepCount)
            withAnimation(.easeInOut(duration: 0.32)) {
                proxy.scrollTo(items[targetIdx].id, anchor: .leading)
            }
        }
    }
}
