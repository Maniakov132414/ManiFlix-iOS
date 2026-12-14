import SwiftUI

struct CatalogSearchView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var query: String = ""
    @State private var results: [MovieItem] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var debounceTask: Task<Void, Never>?

    private let suggestions = ["Hành động", "Khoa học viễn tưởng", "Hình sự", "Tâm lý", "Hoạt hình", "Kinh dị"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { topic in
                            Button {
                                query = topic
                                performSearch(immediate: true)
                            } label: {
                                Text(topic)
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(ManiFlixTheme.primaryText(colorScheme))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                            }
                            .adaptiveGlassCapsule(interactive: true)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if isSearching {
                    HStack {
                        Spacer()
                        ProgressView()
                            .tint(prefs.currentAccentColor)
                        Spacer()
                    }
                    .padding(.vertical, 50)
                } else if results.isEmpty {
                    if !hasSearched && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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
                    }

                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                        Text(hasSearched ? "Không có kết quả cho \"\(query)\"" : "Tìm theo tên phim, tên gốc hoặc diễn viên")
                            .font(.subheadline)
                            .foregroundColor(ManiFlixTheme.secondaryText(colorScheme))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 70)
                } else {
                    let cols = Array(
                        repeating: GridItem(.flexible(), spacing: 11),
                        count: ManiFlixTheme.adaptiveGridColumnCount(width: containerWidth)
                    )
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(results.filter { !appState.isBlocked(slug: $0.slug) }) { movie in
                            NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                                MoviePosterCard(movie: movie)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 92)
                }
            }
            .padding(.vertical, 10)
        }
        .background(ManiFlixTheme.background(scheme: colorScheme).ignoresSafeArea())
        .readContainerWidth($containerWidth)
        .adaptiveSoftScrollEdge()
        .navigationTitle("Tìm kiếm")
        .searchable(text: $query, prompt: "Tên phim, diễn viên...")
        .onChange(of: query) { _ in
            performSearch(immediate: false)
        }
        .onSubmit(of: .search) {
            performSearch(immediate: true)
        }
    }

    private func performSearch(immediate: Bool) {
        debounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            hasSearched = false
            return
        }

        debounceTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 320_000_000)
            }
            guard !Task.isCancelled else { return }
            isSearching = true
            do {
                let res = try await ManiFlixAPI.shared.searchMovies(query: trimmed, page: 1)
                self.results = res.items ?? []
                self.hasSearched = true
            } catch {
                self.results = []
                self.hasSearched = true
            }
            isSearching = false
        }
    }
}
