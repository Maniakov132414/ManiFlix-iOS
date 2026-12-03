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
    @State private var showGenres = false
    @State private var genreQuery = ""

    private var matchingGenres: [SecretMoviesPage.Filter] {
        let query = genreQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? genres : genres.filter { $0.label.localizedStandardContains(query) }
    }

    var body: some View {
        Group {
            if appState.secretMode {
                ScrollView {
                    VStack(spacing: 16) {
                        Button {
                            genreQuery = ""
                            showGenres = true
                        } label: {
                            Label(genre?.label ?? prefs.tr("Thể loại", "Genres"), systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .buttonStyle(.bordered)
                        if failed {
                            Button(prefs.tr("Thử lại", "Retry")) { request = UUID() }
                        } else if let result {
                            if result.items.isEmpty {
                                Text(prefs.tr("Chưa có nội dung.", "No titles."))
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                                ForEach(result.items, id: \.slug) { movie in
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
        .sheet(isPresented: $showGenres) {
            NavigationView {
                List {
                    Button(prefs.tr("Tất cả thể loại", "All genres")) { selectGenre(nil) }
                    ForEach(matchingGenres) { item in
                        Button { selectGenre(item) } label: {
                            HStack {
                                Text(item.label)
                                Spacer()
                                if item.slug == genre?.slug { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                .searchable(text: $genreQuery, prompt: prefs.tr("Tìm thể loại", "Search genres"))
                .navigationTitle(prefs.tr("Thể loại", "Genres"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(prefs.tr("Đóng", "Close")) { showGenres = false }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }

    private func selectGenre(_ selection: SecretMoviesPage.Filter?) {
        showGenres = false
        guard genre?.slug != selection?.slug else { return }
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
            let response = try await ManiFlixAPI.shared.fetchSecretMovies(page: page, genre: genre?.slug)
            guard !Task.isCancelled, appState.secretMode else { return }
            if let filters = response.filters { genres = filters.filter { $0.kind == "genre" } }
            result = response
        } catch {
            guard !Task.isCancelled, appState.secretMode else { return }
            failed = true
        }
    }
}
