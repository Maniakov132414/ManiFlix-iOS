import SwiftUI

struct CatalogSearchView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var query: String = ""
    @State private var showGenrePicker = false
    @FocusState private var editingQuery: Bool

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
            TextField(prefs.tr("Tên phim, diễn viên...", "Film, actor..."), text: $query)
                .textFieldStyle(.plain)
                .focused($editingQuery)
                .submitLabel(.search)
                .disableAutocorrection(true)
                .onSubmit { editingQuery = false }
                .accessibilityIdentifier("catalog-query")
            if !query.isEmpty {
                Button {
                    query = ""
                    editingQuery = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(prefs.tr("Xóa từ khóa", "Clear search"))
                .accessibilityIdentifier("clear-query")
            }
        }
        .frame(minHeight: 48)
        .padding(.leading, 16)
        .padding(.trailing, query.isEmpty ? 16 : 4)
        .adaptiveGlassCapsule(interactive: false)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial)
    }

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    Haptics.impact(.light)
                    showGenrePicker = true
                } label: {
                    HStack(spacing: 8) {
                        Label(prefs.tr("Thể loại", "Genres"), systemImage: "line.3.horizontal.decrease.circle")
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .adaptiveGlassCapsule(interactive: true)
                .padding(.horizontal, 16)

                if term.isEmpty {
                    NavigationLink(destination: ManiFlixMusicView()) {
                        Label(prefs.tr("Nghe nhạc", "Music"), systemImage: "music.note.list")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .adaptiveGlassCard(cornerRadius: 14, interactive: true)
                            .padding(.horizontal, 16)
                    }
                    .buttonStyle(.plain)

                    NavigationLink(destination: UpcomingScheduleView()) {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(prefs.currentAccentColor.opacity(0.18))
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(prefs.currentAccentColor)
                            }
                            .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(prefs.tr("Phim sắp tới", "Upcoming"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                Text(prefs.tr("Những bộ phim sắp ra rạp và chuẩn bị lên sóng.", "What's hitting theaters and coming soon."))
                                    .font(.caption)
                                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                        }
                        .padding(12)
                        .adaptiveGlassCard(cornerRadius: 14, interactive: true)
                        .padding(.horizontal, 16)
                    }
                    .buttonStyle(.plain)
                    Text(prefs.tr("Tìm theo tên phim, tên gốc hoặc diễn viên", "Search by title, original title or actor"))
                        .font(.subheadline)
                        .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 70)
                } else {
                    FilmSearchGrid(query: term, first: .available, width: containerWidth)
                        .padding(.bottom, 92)
                }
            }
            .padding(.vertical, 10)
        }
        .background(ManiFlixTheme.background(scheme: colorScheme).ignoresSafeArea())
        .readContainerWidth($containerWidth)
        .adaptiveSoftScrollEdge()
        .sheet(isPresented: $showGenrePicker) { GenrePickerView() }
        .navigationTitle(prefs.tr("Tìm kiếm", "Search"))
        .safeAreaInset(edge: .top, spacing: 0) { searchBar }
    }
}

/// Reuse the existing schedule while a longer calendar or the catalog loads.
struct FilmSearchGrid: View {
    let query: String
    let first: FilmSearchResults.Section
    let width: CGFloat
    var schedule: UpcomingResponse? = nil
    var scheduleLoading: Bool = false

    private struct Request: Equatable {
        let query: String
        let source: String
    }

    private struct CalendarRequest: Equatable {
        let source: String
        let modified: Int64?
        let needsFull: Bool
    }

    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var completed: Request?
    @State private var catalog: [MovieItem]?
    @State private var calendar: UpcomingResponse?
    @State private var calendarLoading = true
    @State private var selectedItem: UpcomingItem?

    var body: some View {
        let request = Request(query: query, source: prefs.normalizedBaseURL)
        let hasCatalog = completed == request
        let calendarRequest = CalendarRequest(source: request.source, modified: schedule?.updatedAt,
                                              needsFull: first == .available || schedule?.hasMoreReleases == true)
        let releases = calendarRequest.needsFull ? (calendar ?? schedule) : schedule
        let loading = !hasCatalog || scheduleLoading || (calendarRequest.needsFull && calendarLoading)
        let blocked = Set(appState.blockedMovies.map { $0.slug.lowercased() })
        let result = FilmSearchResults(query: query, movies: hasCatalog ? (catalog ?? []) : [],
                                       schedule: releases, blocked: { blocked.contains($0.lowercased()) })
        let sections = result.sections(first: first)
        VStack(alignment: .leading, spacing: 18) {
            ForEach(sections, id: \.self) { section in
                sectionGrid(section, result: result)
            }
            if loading {
                ProgressView()
                    .tint(prefs.currentAccentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else if sections.isEmpty {
                Text(catalog == nil || releases == nil
                     ? prefs.tr("Chưa tải được đầy đủ kết quả. Vui lòng thử lại.", "Some results could not load. Please try again.")
                     : prefs.tr("Không có kết quả cho “\(query)”", "No results for “\(query)”"))
                    .font(.subheadline)
                    .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            }
        }
        .padding(.horizontal, 16)
        .sheet(item: $selectedItem) { UpcomingDetailSheet(item: $0) }
        .task(id: request) {
            guard completed != request else { return }
            do { try await Task.sleep(nanoseconds: 320_000_000) }
            catch { return }
            let response = try? await ManiFlixAPI.shared.searchMovies(query: request.query, page: 1)
            guard !Task.isCancelled, request.source == prefs.normalizedBaseURL else { return }
            catalog = response.map { $0.items ?? [] }
            completed = request
        }
        .task(id: calendarRequest) {
            guard calendarRequest.needsFull else { return }
            await loadCalendar(source: request.source)
        }
    }

    private func sectionGrid(_ section: FilmSearchResults.Section, result: FilmSearchResults) -> some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 11),
                         count: ManiFlixTheme.adaptiveGridColumnCount(width: width))
        return VStack(alignment: .leading, spacing: 12) {
            Text(section == .upcoming ? prefs.tr("Sắp chiếu", "Upcoming") : prefs.tr("Có bản xem", "Watch now"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: cols, spacing: 14) {
                if section == .upcoming {
                    ForEach(result.upcoming) { item in
                        UpcomingPosterCard(item: item) {
                            Haptics.impact(.light)
                            selectedItem = item
                        }
                    }
                } else {
                    ForEach(result.available) { movie in
                        NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                            MoviePosterCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @MainActor
    private func loadCalendar(source: String) async {
        calendarLoading = true
        calendar = nil
        let saved = await UpcomingScheduleCache.shared.load(source: source)
        guard !Task.isCancelled, source == prefs.normalizedBaseURL else { return }
        calendar = first == .available ? saved : nil
        defer { if !Task.isCancelled { calendarLoading = false } }
        guard let fresh = try? await ManiFlixAPI.shared.fetchUpcoming(full: true),
              !Task.isCancelled, source == prefs.normalizedBaseURL,
              await UpcomingScheduleCache.shared.save(fresh, source: source),
              !Task.isCancelled, source == prefs.normalizedBaseURL else { return }
        calendar = fresh
    }
}
