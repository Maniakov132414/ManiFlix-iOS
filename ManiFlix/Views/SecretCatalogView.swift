import SwiftUI

struct SecretMoviesPage: Decodable {
    struct Pagination: Decodable { let totalPages: Int? }

    struct Filter: Decodable, Identifiable {
        let slug: String
        let label: String
        let kind: String
        var id: String { slug }
    }

    let filters: [Filter]?
    let items: [MovieItem]
    let pagination: Pagination?
}

struct SecretCatalogView: View {
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var page = 1
    @State private var request = UUID()
    @State private var result: SecretMoviesPage?
    @State private var failed = false

    @State private var genres: [SecretMoviesPage.Filter] = []
    @State private var genre: SecretMoviesPage.Filter?
    @State private var kind = "genre"
    @State private var showGenres = false

    init(initialFilter: SecretMoviesPage.Filter? = nil) {
        _genre = State(initialValue: initialFilter)
        _kind = State(initialValue: initialFilter?.kind ?? "genre")
    }
    @State private var genreQuery = ""

    @State private var genreLoadFailed = false
    @State private var loadingGenres = false
    @State private var genreRetry = 0

    var body: some View {
        Group {
            if appState.secretMode {
                ScrollView {
                    VStack(spacing: 16) {
                        Button {
                            genreQuery = ""
                            kind = genre?.kind ?? "genre"
                            showGenres = true
                        } label: {
                            Label(genre?.label ?? prefs.tr("Thể loại", "Genres"), systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .buttonStyle(.bordered)
                        if failed {
                            Button(prefs.tr("Thử lại", "Retry")) { request = UUID() }
                        } else if let result {
                            let visible = result.items.filter { !appState.isBlocked(slug: $0.slug) }
                            if visible.isEmpty {
                                Text(prefs.tr("Chưa có nội dung.", "No titles."))
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                                ForEach(visible, id: \.slug) { movie in
                                    NavigationLink(destination: MovieDetailView(slug: movie.slug, seedMovie: movie)) {
                                        MoviePosterCard(movie: movie)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            let total = result.pagination?.totalPages ?? 1
                            if total > 1 {
                                HStack {
                                    Button(prefs.tr("Trang trước", "Previous")) { changePage(-1) }
                                        .disabled(page <= 1)
                                    Text("\(page) / \(total)")
                                    Button(prefs.tr("Trang sau", "Next")) { changePage(1) }
                                        .disabled(page >= total)
                                }
                            }
                        } else {
                            ProgressView()
                        }
                    }
                    .padding()
                }
                .id(page)
                .task(id: request) { await load() }
            }
        }
        .navigationTitle(prefs.tr("Bí mật", "Secret"))
        .onChange(of: appState.secretMode) { active in
            if !active {
                showGenres = false
                genres = []
                genreQuery = ""
                result = nil
            }
        }
        .sheet(isPresented: $showGenres) {
            NavigationView {
                List {
                    Picker(prefs.tr("Bộ lọc", "Filter"), selection: $kind) {
                        Text(prefs.tr("Thể loại", "Genres")).tag("genre")
                        Text(prefs.tr("Quốc gia", "Country")).tag("country")
                    }.pickerStyle(.segmented)
                    if loadingGenres { ProgressView() }
                    if !loadingGenres && !genreLoadFailed && genres.isEmpty && !genreQuery.isEmpty {
                        Text(prefs.tr("Không tìm thấy thẻ phù hợp.", "No matching tags."))
                    }
                    if genreLoadFailed {
                        Button(prefs.tr("Thử lại", "Retry")) { genreRetry += 1 }
                    }
                    Button(prefs.tr("Bỏ bộ lọc", "Clear filter")) { selectGenre(nil) }
                    ForEach(genres) { item in
                        Button { selectGenre(item) } label: {
                            HStack {
                                Text(item.label)
                                Spacer()
                                if item.kind == genre?.kind && item.slug == genre?.slug { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                .task(id: "\(kind):\(genreQuery):\(genreRetry)") { await loadGenres() }
                .searchable(text: $genreQuery, prompt: prefs.tr("Tìm thẻ khác", "Search other tags"))
                .navigationTitle(prefs.tr("Bộ lọc", "Filters"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(prefs.tr("Đóng", "Close")) { showGenres = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }

    @MainActor
    private func loadGenres() async {
        let query = genreQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        genres = []
        genreLoadFailed = false
        loadingGenres = true
        do {
            if !query.isEmpty { try await Task.sleep(nanoseconds: 220_000_000) }
            let found = try await ManiFlixAPI.shared.fetchSecretGenres(query: query, kind: kind)
            guard !Task.isCancelled, appState.secretMode else { return }
            genres = found
            loadingGenres = false
        } catch {
            guard !Task.isCancelled, appState.secretMode else { return }
            genreLoadFailed = true
            loadingGenres = false
        }
    }

    private func selectGenre(_ selection: SecretMoviesPage.Filter?) {
        showGenres = false
        guard genre?.slug != selection?.slug || genre?.kind != selection?.kind else { return }
        genre = selection
        page = 1
        result = nil
        request = UUID()
    }

    private func changePage(_ step: Int) {
        page += step
        result = nil
        request = UUID()
    }

    @MainActor
    private func load() async {
        failed = false
        do {
            let response = try await ManiFlixAPI.shared.fetchSecretMovies(
                page: page,
                genre: genre?.kind == "genre" ? genre?.slug : nil,
                country: genre?.kind == "country" ? genre?.slug : nil
            )
            guard !Task.isCancelled, appState.secretMode else { return }
            result = response
        } catch {
            guard !Task.isCancelled, appState.secretMode else { return }
            failed = true
        }
    }
}
