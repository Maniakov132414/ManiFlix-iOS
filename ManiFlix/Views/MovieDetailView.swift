import SwiftUI

struct MovieDetailView: View {
    let slug: String
    let seedMovie: MovieItem?
    var seedOverview: String? = nil

    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var detail: MovieDetail?
    @State private var servers: [EpisodeServer] = []
    @State private var franchiseMeta: FranchiseResponse?
    @State private var franchiseSeasons: [FranchiseSeason] = []
    @State private var relatedMovies: [MovieItem] = []
    private struct TagSelection: Identifiable {
        let name: String
        let slug: String?
        let country: Bool
        var id: String { (country ? "country:" : "genre:") + (slug ?? name) }
    }
    @State private var selectedTag: TagSelection?
    @State private var selectedServerIdx = 0
    @State private var isFranchiseExpanded = true
    @State private var isLoading = true
    @State private var errorMsg: String?
    @State private var secondaryTask: Task<Void, Never>?

    private var isTwoPane: Bool {
        containerWidth >= 640
    }

    private var panePadding: CGFloat {
        isTwoPane ? 0 : 16
    }

    private var heroArtworkURL: URL? {
        detail?.displayPosterURL ?? seedMovie?.displayPosterURL ?? detail?.displayThumbURL ?? seedMovie?.displayThumbURL
    }

    private var resumeEntry: HistoryEntry? {
        appState.history.first(where: { $0.slug == (detail?.slug ?? slug) })
    }

    var body: some View {
        ZStack(alignment: .top) {
            ManiFlixTheme.background(scheme: colorScheme)
                .ignoresSafeArea()

            AmbientArtworkBackground(url: heroArtworkURL, height: 420)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isLoading {
                        loadingContentView
                    } else if let err = errorMsg {
                        errorRetryContentView(err)
                    } else if let movie = detail {
                        if isTwoPane {
                            HStack(alignment: .top, spacing: 28) {
                                VStack(alignment: .leading, spacing: 18) {
                                    headerBanner
                                    actionButtonsRow(movie: movie)
                                    metadataBadges(movie: movie)
                                    if !movie.plainSynopsis.isEmpty {
                                        synopsisSection(movie: movie)
                                    }
                                    creditsSection(movie: movie)
                                }
                                .frame(maxWidth: 360, alignment: .leading)

                                VStack(alignment: .leading, spacing: 18) {
                                    if franchiseSeasons.count > 1 {
                                        franchiseSection
                                    }
                                    episodeSelectorSection(movie: movie)
                                    MovieCommunitySection(slug: movie.slug)
                                    if !relatedMovies.isEmpty {
                                        relatedMoviesRail
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                        } else {
                            headerBanner
                            actionButtonsRow(movie: movie)
                            metadataBadges(movie: movie)

                            if franchiseSeasons.count > 1 {
                                franchiseSection
                            }

                            episodeSelectorSection(movie: movie)

                            if !movie.plainSynopsis.isEmpty {
                                synopsisSection(movie: movie)
                            }

                            creditsSection(movie: movie)

                            MovieCommunitySection(slug: movie.slug)
                                .padding(.horizontal, panePadding)

                            if !relatedMovies.isEmpty {
                                relatedMoviesRail
                            }
                        }
                    } else {
                        headerBanner
                    }
                }
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(item: $selectedTag) { tag in
            if slug.lowercased().hasPrefix("bm-") {
                if appState.secretMode, let key = tag.slug {
                    NavigationView {
                        SecretCatalogView(initialFilter: .init(slug: key, label: tag.name, kind: tag.country ? "country" : "genre"))
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button(prefs.tr("Đóng", "Close")) { selectedTag = nil }
                                }
                            }
                    }.navigationViewStyle(.stack)
                }
            } else {
                GenreResultsView(label: tag.name, slug: tag.slug, isCountry: tag.country)
            }
        }
        .readContainerWidth($containerWidth)
        .adaptiveSoftScrollEdge()
        .navigationBarTitleDisplayMode(.inline)
        .task(id: slug) {
            await loadDetail()
        }
        .onDisappear {
            secondaryTask?.cancel()
            secondaryTask = nil
        }
    }

    @ViewBuilder
    private var loadingContentView: some View {
        let trimmedSeedOverview = (seedOverview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        headerBanner
        if let seed = seedMovie {
            seedMetadataBadges(movie: seed)
        }
        HStack(spacing: 10) {
            ProgressView()
                .tint(prefs.currentAccentColor)
            Text(prefs.tr("Đang tải danh sách tập...", "Loading episodes..."))
                .font(.subheadline.weight(.medium))
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .adaptiveGlassCard(cornerRadius: 14)
        .padding(.horizontal, isTwoPane ? 20 : 16)

        if !trimmedSeedOverview.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(prefs.tr("Giới thiệu", "Synopsis"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                Text(trimmedSeedOverview)
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .lineSpacing(3.5)
            }
            .padding(.horizontal, isTwoPane ? 20 : 16)
        }
    }

    @ViewBuilder
    private func errorRetryContentView(_ err: String) -> some View {
        headerBanner
        if let seed = seedMovie {
            seedMetadataBadges(movie: seed)
        }
        VStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.title2)
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
            Text(err)
                .font(.subheadline)
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                .multilineTextAlignment(.center)
            Button {
                Task { await loadDetail() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                    Text(prefs.tr("Thử lại", "Retry"))
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundColor(ManiFlixTheme.accentInkColor)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(prefs.currentAccentColor)
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .adaptiveGlassCard(cornerRadius: 16)
        .padding(.horizontal, isTwoPane ? 20 : 16)
    }

    private func seedMetadataBadges(movie: MovieItem) -> some View {
        let hasBadges = (movie.quality?.isEmpty == false) ||
            (movie.episode_current?.isEmpty == false) ||
            !(movie.country ?? []).isEmpty ||
            !(movie.category ?? []).isEmpty

        return Group {
            if hasBadges {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        if let q = movie.quality, !q.isEmpty { badgePill(q) }
                        if let ep = movie.episode_current, !ep.isEmpty { badgePill(ep) }
                        tagButtons(countries: movie.country ?? [], genres: movie.category ?? [])
                    }
                    .padding(.horizontal, isTwoPane ? 20 : 16)
                }
            }
        }
    }

    private func synopsisSection(movie: MovieDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Giới thiệu")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
            Text(movie.plainSynopsis)
                .font(.subheadline)
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                .lineSpacing(3.5)
        }
        .padding(.horizontal, panePadding)
        .padding(.top, 4)
    }

    private var headerTitleText: String {
        detail?.localizedPrimaryTitle(prefs.uiLanguage) ?? seedMovie?.localizedPrimaryTitle(prefs.uiLanguage) ?? ""
    }

    private var headerOriginText: String? {
        detail?.localizedSecondaryTitle(prefs.uiLanguage) ?? seedMovie?.localizedSecondaryTitle(prefs.uiLanguage)
    }

    private var headerMetaText: String? {
        let rawYear = detail?.year?.value ?? seedMovie?.year?.value
        let yearStr: String? = (rawYear ?? 0) > 0 ? String(rawYear!) : nil
        let timeStr = detail?.time ?? seedMovie?.time
        let langStr = detail?.lang ?? seedMovie?.lang
        let parts = [yearStr, timeStr, langStr].compactMap { val -> String? in
            guard let v = val, !v.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return v
        }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private var headerBanner: some View {
        VStack(spacing: 14) {
            CachedPosterImage(
                url: heroArtworkURL,
                fallbackURL: detail?.displayThumbURL ?? seedMovie?.displayThumbURL,
                maxPixelSize: 480
            )
                .frame(width: 158, height: 228)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
                )
                .padding(.top, 10)

            VStack(spacing: 5) {
                Text(headerTitleText)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, isTwoPane ? 8 : 20)

                if let orig = headerOriginText {
                    Text(orig)
                        .font(.subheadline)
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, isTwoPane ? 10 : 24)
                }

                if let meta = headerMetaText {
                    Text(meta)
                        .font(.caption.weight(.medium))
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func actionButtonsRow(movie: MovieDetail) -> some View {
        let epCount = servers[safe: selectedServerIdx]?.server_data.count ?? 0
        let targetIdx: Int = {
            guard let resume = resumeEntry, let idx = resume.episodeIndex, idx >= 0, idx < epCount else { return 0 }
            return idx
        }()
        let playLabel: String = {
            if let resume = resumeEntry, let epTitle = resume.episodeName, !epTitle.isEmpty, targetIdx < epCount {
                return "Xem tiếp • \(epTitle)"
            }
            return "Phát"
        }()

        let itemForMenu = MovieItem(
            _id: movie._id,
            name: movie.name,
            slug: movie.slug,
            origin_name: movie.origin_name,
            poster_url: movie.poster_url,
            thumb_url: movie.thumb_url,
            year: movie.year,
            type: movie.type,
            quality: movie.quality,
            lang: movie.lang,
            episode_current: movie.episode_current,
            time: movie.time,
            category: movie.category,
            country: movie.country
        )

        return HStack(spacing: 10) {
            Button {
                appState.startPlayback(movie: movie, servers: servers, serverIndex: selectedServerIdx, episodeIndex: targetIdx)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                        .font(.subheadline)
                    Text(playLabel)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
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
            .disabled(servers[safe: selectedServerIdx]?.server_data.isEmpty ?? true)

            Button {
                Task { await appState.toggleFavorite(movie: movie) }
            } label: {
                Image(systemName: appState.isFavorite(slug: movie.slug) ? "bookmark.fill" : "bookmark")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(appState.isFavorite(slug: movie.slug) ? prefs.currentAccentColor : ManiFlixTheme.primaryText(colorScheme))
                    .frame(width: 46, height: 46)
            }
            .adaptiveGlassCard(cornerRadius: 12, interactive: true)

            Menu {
                MovieContextMenuItems(movie: itemForMenu)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .frame(width: 46, height: 46)
            }
            .adaptiveGlassCard(cornerRadius: 12, interactive: true)
        }
        .padding(.horizontal, panePadding)
    }

    private func metadataBadges(movie: MovieDetail) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                if let q = movie.quality, !q.isEmpty { badgePill(q) }
                if let ep = movie.episode_current, !ep.isEmpty { badgePill(ep) }
                tagButtons(countries: movie.country ?? [], genres: movie.category ?? [])
            }
            .padding(.horizontal, panePadding)
        }
    }

    @ViewBuilder
    private func tagButtons(countries: [MovieTag], genres: [MovieTag]) -> some View {
        ForEach(countries) { tag in tagButton(tag, country: true) }
        ForEach(genres) { tag in tagButton(tag, country: false) }
    }

    @ViewBuilder
    private func tagButton(_ tag: MovieTag, country: Bool) -> some View {
        if let name = tag.name, !name.isEmpty {
            if slug.lowercased().hasPrefix("bm-") && (tag.slug?.isEmpty != false || !appState.secretMode) {
                badgePill(name)
            } else {
                Button {
                    selectedTag = TagSelection(name: name, slug: tag.slug, country: country)
                } label: {
                    badgePill(name).frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityHint(prefs.tr("Xem phim cùng thẻ", "Browse titles with this tag"))
                .buttonStyle(.plain)
            }
        }
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundColor(ManiFlixTheme.primaryText(colorScheme).opacity(0.88))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .adaptiveGlassCapsule(interactive: false)
    }

    private var franchiseSection: some View {
        let headerTitle = franchiseMeta?.localizedHeader(uiLang: prefs.uiLanguage, count: franchiseSeasons.count)
            ?? (prefs.uiLanguage == "en" ? "Franchise (\(franchiseSeasons.count) parts)" : "Các phần phim (\(franchiseSeasons.count))")
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isFranchiseExpanded.toggle()
                }
                Haptics.impact(.light)
            } label: {
                HStack(spacing: 8) {
                    Text(headerTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                    Spacer()

                    Text(isFranchiseExpanded ? prefs.tr("Thu gọn", "Collapse") : prefs.tr("Mở rộng", "Expand"))
                        .font(.caption.weight(.medium))
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))

                    Image(systemName: isFranchiseExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(prefs.currentAccentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isFranchiseExpanded {
                if #available(iOS 16.0, *) {
                    WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(franchiseSeasons) { season in
                            franchiseSeasonChip(season)
                        }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(franchiseSeasons) { season in
                            franchiseSeasonChip(season)
                        }
                    }
                }
            }
        }
        .padding(14)
        .adaptiveGlassCard(cornerRadius: 14)
        .padding(.horizontal, panePadding)
    }

    private func franchiseSeasonChip(_ season: FranchiseSeason) -> some View {
        let isCurrent = season.slug == (detail?.slug ?? slug)
        return NavigationLink(destination: MovieDetailView(slug: season.slug, seedMovie: nil)) {
            Text(season.localizedLabel(uiLang: prefs.uiLanguage, meta: franchiseMeta, allSeasons: franchiseSeasons))
                .font(.caption.weight(isCurrent ? .semibold : .medium))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isCurrent ? prefs.currentAccentColor.opacity(0.24) : ManiFlixTheme.cardFill(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isCurrent ? prefs.currentAccentColor : ManiFlixTheme.cardStroke(colorScheme), lineWidth: isCurrent ? 1.2 : 0.6)
                )
        }
        .buttonStyle(.plain)
        .disabled(isCurrent)
    }

    private func episodeSelectorSection(movie: MovieDetail) -> some View {
        let watchedEpIdx = resumeEntry?.episodeIndex
        return VStack(alignment: .leading, spacing: 12) {
            if !servers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(servers.enumerated()), id: \.offset) { idx, srv in
                            let selected = selectedServerIdx == idx
                            Button {
                                selectedServerIdx = idx
                                Haptics.impact(.light)
                            } label: {
                                Text(srv.server_name)
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(selected ? .white : ManiFlixTheme.primaryText(colorScheme))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6.5)
                            }
                            .adaptiveGlassCapsule(
                                interactive: true,
                                tint: selected ? prefs.currentAccentColor : nil
                            )
                        }
                    }
                    .padding(.horizontal, panePadding)
                }

                if let activeSrv = servers[safe: selectedServerIdx] {
                    Text("Danh sách tập (\(activeSrv.server_data.count))")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                        .padding(.horizontal, panePadding)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                        ForEach(Array(activeSrv.server_data.enumerated()), id: \.offset) { epIdx, ep in
                            let isWatchedEp = watchedEpIdx == epIdx
                            Button {
                                appState.startPlayback(
                                    movie: movie,
                                    servers: servers,
                                    serverIndex: selectedServerIdx,
                                    episodeIndex: epIdx
                                )
                            } label: {
                                Text(ep.name)
                                    .font(.caption.weight(isWatchedEp ? .semibold : .medium))
                                    .foregroundColor(isWatchedEp ? prefs.currentAccentColor : ManiFlixTheme.primaryText(colorScheme))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9.5)
                            }
                            .adaptiveGlassCard(
                                cornerRadius: 9,
                                interactive: true,
                                tint: isWatchedEp ? prefs.currentAccentColor : nil
                            )
                        }
                    }
                    .padding(.horizontal, panePadding)
                }
            }
        }
    }

    @ViewBuilder
    private func creditsSection(movie: MovieDetail) -> some View {
        let directors = (movie.director ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let actors = (movie.actor ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let countries = (movie.country ?? [])
            .compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if !directors.isEmpty || !actors.isEmpty || !countries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Thông tin thêm")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                if !countries.isEmpty {
                    creditRow(title: "Quốc gia", value: countries.joined(separator: ", "))
                }
                if !directors.isEmpty {
                    creditRow(title: "Đạo diễn", value: directors.joined(separator: ", "))
                }
                if !actors.isEmpty {
                    creditRow(title: "Diễn viên", value: actors.prefix(12).joined(separator: ", "))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlassCard(cornerRadius: 14)
            .padding(.horizontal, panePadding)
        }
    }

    private func creditRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
            Text(value)
                .font(.caption)
                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var relatedMoviesRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Có thể bạn cũng thích")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                .padding(.horizontal, panePadding)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 11) {
                    ForEach(relatedMovies) { item in
                        NavigationLink(destination: MovieDetailView(slug: item.slug, seedMovie: item)) {
                            MoviePosterCard(movie: item)
                                .frame(width: 118)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, panePadding)
            }
        }
        .padding(.top, 4)
    }

    private func loadDetail() async {
        secondaryTask?.cancel()
        secondaryTask = nil
        isLoading = true
        errorMsg = nil
        detail = nil
        servers = []
        franchiseMeta = nil
        franchiseSeasons = []
        relatedMovies = []
        selectedServerIdx = 0

        do {
            let res = try await ManiFlixAPI.shared.fetchMovieDetail(slug: slug)
            guard !Task.isCancelled else { return }
            guard let movie = res.movie else {
                self.errorMsg = (res.msg?.isEmpty == false) ? res.msg : prefs.tr("Không tìm thấy thông tin phim.", "Movie details unavailable.")
                self.isLoading = false
                return
            }

            self.detail = movie
            self.servers = (res.episodes ?? []).filter { !$0.server_data.isEmpty }
            self.isLoading = false

            let targetSlug = movie.slug
            guard !targetSlug.lowercased().hasPrefix("bm-"), !slug.lowercased().hasPrefix("bm-") else { return }
            secondaryTask = Task {
                async let relatedTask: Void = loadRelatedMovies(for: movie)
                if let fr = try? await ManiFlixAPI.shared.fetchFranchise(slug: targetSlug),
                   !Task.isCancelled, detail?.slug == targetSlug {
                    await applyFranchise(fr, for: targetSlug)
                }
                _ = await relatedTask
            }
        } catch {
            if !Task.isCancelled {
                self.errorMsg = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    @MainActor
    private func applyFranchise(_ response: FranchiseResponse, for current: String) async {
        // One hop only. Keep the original detail usable while validating the new server.
        var activeSlug = current
        if let key = response.replacementSlug(for: current), !appState.isBlocked(slug: key),
           let replacement = try? await ManiFlixAPI.shared.fetchMovieDetail(slug: key),
           let movie = replacement.movie, movie.slug == key, replacement.status != false,
           let sources = replacement.episodes?.filter({ !$0.server_data.isEmpty }),
           let first = sources.firstIndex(where: {
               $0.server_data.first?.link_m3u8?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
           }) {
            guard !Task.isCancelled, detail?.slug == current else { return }
            detail = movie
            servers = sources
            selectedServerIdx = first
            activeSlug = key
            relatedMovies.removeAll { $0.slug == key }
        }
        guard !Task.isCancelled, detail?.slug == activeSlug else { return }
        franchiseMeta = response
        franchiseSeasons = response.parts(including: activeSlug).filter {
            !appState.isBlocked(slug: $0.slug) && (activeSlug == current || $0.slug != current)
        }
    }

    private func loadRelatedMovies(for movie: MovieDetail?) async {
        guard let movie = movie else { return }
        var candidates: [MovieItem] = []

        if let genreSlug = movie.category?.first(where: { !($0.slug ?? "").isEmpty })?.slug,
           let res = try? await ManiFlixAPI.shared.fetchGenre(slug: genreSlug, page: 1) {
            candidates = res.items ?? []
        }

        if candidates.isEmpty {
            let catType: String
            switch movie.type {
            case "hoathinh": catType = "hoat-hinh"
            case "series": catType = "phim-bo"
            case "tvshows": catType = "tv-shows"
            default: catType = "phim-le"
            }
            if let res = try? await ManiFlixAPI.shared.fetchCategory(type: catType, page: 1) {
                candidates = res.items ?? []
            }
        }

        if candidates.isEmpty, let firstWord = movie.name.split(separator: " ").first {
            if let res = try? await ManiFlixAPI.shared.searchMovies(query: String(firstWord), page: 1) {
                candidates = res.items ?? []
            }
        }

        guard !Task.isCancelled else { return }
        self.relatedMovies = Array(
            candidates
                .filter { $0.slug != slug && $0.slug != detail?.slug && !appState.isBlocked(slug: $0.slug) }
                .prefix(12)
        )
    }
}

struct MovieCommunitySection: View {
    let slug: String

    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.colorScheme) private var colorScheme

    @State private var likesCount: Int = 0
    @State private var userLiked: Bool = false
    @State private var comments: [MovieComment] = []
    @State private var isLoading = true
    @State private var isTogglingLike = false
    @State private var commentText = ""
    @State private var isSubmitting = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("Cộng đồng & Bình luận")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                Spacer()

                Button {
                    Task { await toggleLike() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: userLiked ? "heart.fill" : "heart")
                            .font(.caption.weight(.semibold))
                        Text("\(likesCount)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                    .foregroundColor(userLiked ? .white : ManiFlixTheme.primaryText(colorScheme))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(userLiked ? prefs.currentAccentColor : ManiFlixTheme.cardFill(colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(userLiked ? prefs.currentAccentColor : ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.7)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isTogglingLike)
            }

            HStack(spacing: 8) {
                TextField(
                    appState.isLoggedIn ? "Viết bình luận..." : "Bình luận (nhanh hoặc đăng nhập)...",
                    text: $commentText
                )
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(ManiFlixTheme.cardFill(colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.6)
                )

                Button {
                    Task { await submitComment() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(.white)
                        } else {
                            Text("Gửi")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .foregroundColor(ManiFlixTheme.accentInkColor)
                    .frame(width: 62, height: 39)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(canSubmit ? prefs.currentAccentColor : prefs.currentAccentColor.opacity(0.45))
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit || isSubmitting)
            }

            if let err = errorText, !err.isEmpty {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(prefs.currentAccentColor)
                    Text("Đang tải bình luận...")
                        .font(.caption)
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                }
                .padding(.vertical, 6)
            } else if comments.isEmpty {
                Text("Chưa có bình luận nào. Hãy là người đầu tiên nhận xét!")
                    .font(.caption)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(comments) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(item.author)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))

                                if item.isAdmin == true {
                                    Text("Admin")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(prefs.currentAccentColor)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(prefs.currentAccentColor.opacity(0.16))
                                        )
                                }

                                Spacer()

                                if let createdAt = item.createdAt, createdAt > 0 {
                                    Text(Self.formatCommentDate(createdAt))
                                        .font(.caption2)
                                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                }
                            }

                            Text(item.text)
                                .font(.subheadline)
                                .foregroundColor(ManiFlixTheme.primaryText(colorScheme).opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(ManiFlixTheme.cardFill(colorScheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(ManiFlixTheme.cardStroke(colorScheme), lineWidth: 0.5)
                        )
                    }
                }
            }
        }
        .padding(14)
        .adaptiveGlassCard(cornerRadius: 16)
        .task(id: slug) {
            await loadCommunity()
        }
    }

    private var canSubmit: Bool {
        let len = commentText.trimmingCharacters(in: .whitespacesAndNewlines).count
        return len >= 2 && len <= 500
    }

    private func loadCommunity() async {
        isLoading = true
        errorText = nil
        do {
            let res = try await ManiFlixAPI.shared.fetchMovieCommunity(slug: slug, token: appState.token)
            likesCount = res.likes ?? 0
            userLiked = res.userLiked ?? false
            comments = res.comments ?? []
        } catch {
            // Keep silent on initial load failure unless empty
        }
        isLoading = false
    }

    private func toggleLike() async {
        guard !isTogglingLike else { return }
        isTogglingLike = true
        errorText = nil
        defer { isTogglingLike = false }
        do {
            let res = try await ManiFlixAPI.shared.toggleMovieLike(slug: slug, token: appState.token)
            if let likes = res.likes { likesCount = likes }
            if let liked = res.userLiked { userLiked = liked }
            Haptics.impact(.light)
        } catch {
            errorText = error.localizedDescription
            Haptics.notify(.error)
        }
    }

    private func submitComment() async {
        let trimmed = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            errorText = "Bình luận cần ít nhất 2 ký tự."
            return
        }
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            let res = try await ManiFlixAPI.shared.postMovieComment(
                slug: slug,
                text: trimmed,
                token: appState.token
            )
            if let updated = res.comments {
                comments = updated
            } else {
                await loadCommunity()
            }
            commentText = ""
            Haptics.notify(.success)
        } catch {
            errorText = error.localizedDescription
            Haptics.notify(.error)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "dd/MM HH:mm"
        return df
    }()

    private static func formatCommentDate(_ millis: Double) -> String {
        let date = Date(timeIntervalSince1970: millis / 1000.0)
        return dateFormatter.string(from: date)
    }
}
