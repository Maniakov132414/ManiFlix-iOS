import SwiftUI

struct SecretMoviesPage: Decodable {
    struct Pagination: Decodable { let totalPages: Int? }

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

    var body: some View {
        Group {
            if appState.secretMode {
                ScrollView {
                    VStack(spacing: 16) {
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
            let response = try await ManiFlixAPI.shared.fetchSecretMovies(page: page)
            guard !Task.isCancelled, appState.secretMode else { return }
            result = response
        } catch {
            guard !Task.isCancelled, appState.secretMode else { return }
            failed = true
        }
    }
}
