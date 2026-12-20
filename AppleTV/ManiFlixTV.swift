import SwiftUI
import AVKit

@main
struct ManiFlixTV: App {
    var body: some Scene {
        WindowGroup {
            Cinema().preferredColorScheme(.dark)
        }
    }
}

private enum SectionTV: String, CaseIterable {
    case discover = "Khám phá", movies = "Phim lẻ", series = "Phim bộ", anime = "Hoạt hình", saved = "Tủ phim", search = "Tìm"
    var symbol: String {
        switch self {
        case .discover: return "sparkles.tv"
        case .movies: return "film"
        case .series: return "tv"
        case .anime: return "wand.and.stars"
        case .saved: return "bookmark"
        case .search: return "magnifyingglass"
        }
    }
}

private struct Cinema: View {
    @State private var selection = SectionTV.discover
    @State private var saved = (try? JSONDecoder().decode([Film].self, from: UserDefaults.standard.data(forKey: "shelf") ?? Data())) ?? []
    var body: some View {
        TabView(selection: $selection) {
            ForEach(SectionTV.allCases, id: \.self) { section in
                NavigationStack {
                    Catalog(section: section, saved: $saved)
                }
                .tabItem { Label(section.rawValue, systemImage: section.symbol) }
                .tag(section)
            }
        }
        .onChange(of: saved) { films in
            if let data = try? JSONEncoder().encode(films) { UserDefaults.standard.set(data, forKey: "shelf") }
        }
    }
}

private struct SceneArt: View {
    let film: Film?
    var body: some View {
        ZStack {
            Color(red: 0.025, green: 0.036, blue: 0.065)
            GeometryReader { proxy in
                AsyncImage(url: film?.backdrop) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Color.clear }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .clipped()
            }
            LinearGradient(colors: [.black.opacity(0.92), .black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .black.opacity(0.32), location: 0),
                                   .init(color: .clear, location: 0.3),
                                   .init(color: Color(red: 0.025, green: 0.036, blue: 0.065), location: 0.88)],
                           startPoint: .top, endPoint: .bottom)
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

private struct Headline: View {
    let film: Film
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "play.fill").foregroundStyle(.orange)
                Text("ManiFlix").font(.system(size: 36, weight: .bold, design: .rounded))
            }
            Text(film.name).font(.system(size: 78, weight: .bold)).lineLimit(2).minimumScaleFactor(0.68)
            if let original = film.origin_name, original != film.name {
                Text(original).font(.title3).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            Text(film.caption).font(.system(size: 27, weight: .semibold)).lineLimit(1)
        }.frame(maxWidth: 1020, alignment: .leading)
    }
}

private struct Catalog: View {
    let section: SectionTV
    @Binding var saved: [Film]
    @State private var list = [Film]()
    @State private var text = ""
    @State private var loading = true
    @State private var failed = false
    @State private var page = 1
    @State private var more = true
    @FocusState private var focus: String?
    private var films: [Film] { section == .saved ? saved : list }
    private var featured: Film? { films.first { $0.slug == focus } ?? films.first }
    var body: some View {
        ZStack(alignment: .leading) {
            SceneArt(film: featured)
            VStack(alignment: .leading, spacing: 20) {
                if section == .search {
                    TextField("Nhập tên phim", text: $text).frame(maxWidth: 880)
                }
                if let film = featured {
                    Headline(film: film).id(film.slug)
                        .frame(height: section == .search ? 300 : 375, alignment: .bottomLeading)
                    HStack {
                        Text(section == .discover ? "Mới cập nhật" : section.rawValue).font(.headline)
                        Spacer()
                        if let i = films.firstIndex(where: { $0.slug == focus }) {
                            Text("\(i + 1) / \(films.count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.top, 25)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .center, spacing: 38) {
                            ForEach(films) { item in
                                NavigationLink(value: item) {
                                    AsyncImage(url: item.poster) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        ZStack { Color(white: 0.15); Text(item.name).lineLimit(3).padding(18) }
                                    }
                                    .frame(width: 262, height: 393).clipped()
                                }
                                .buttonStyle(.card).focused($focus, equals: item.slug)
                                .accessibilityLabel(item.name)
                                .accessibilityIdentifier("poster-" + item.slug)
                                .accessibilityLabel(item.name)
                            }
                            if more && section != .saved {
                                Button("Xem thêm") { Task { await load(page + 1, term: text) } }
                                    .disabled(loading)
                            }
                        }.padding(.vertical, 35).padding(.horizontal, 20)
                    }.frame(height: 470)
                } else if loading {
                    ProgressView("Đang tải phim…")
                } else if !failed {
                    Text(section == .saved ? "Chọn Lưu vào tủ trên trang phim để xem lại ở đây." :
                         section == .search && text.isEmpty ? "Tìm theo tên tiếng Việt hoặc tên gốc." : "Chưa tìm thấy phim.")
                        .foregroundStyle(.secondary)
                }
                if failed { Button("Không tải được phim. Thử lại") { Task { await load(list.isEmpty ? 1 : page + 1, term: text) } } }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationDestination(for: Film.self) { film in FilmScreen(film: film, saved: $saved) }
        .task(id: text) {
            if section == .search {
                list = []
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { loading = false; failed = false; return }
                try? await Task.sleep(nanoseconds: 380_000_000)
            }
            if !Task.isCancelled && list.isEmpty { await load(1, term: text) }
        }
    }

    @MainActor private func load(_ number: Int, term: String) async {
        guard section != .saved else { loading = false; return }
        var route = "category"
        var query = [URLQueryItem(name: "page", value: String(number))]
        switch section {
        case .search:
            route = "search"
            query.append(URLQueryItem(name: "q", value: term))
        case .discover: route = "movies"
        default:
            let type = section == .anime ? "hoat-hinh" : section == .series ? "phim-bo" : "phim-le"
            query.append(URLQueryItem(name: "type", value: type))
        }
        loading = true
        failed = false
        do {
            let result: Page = try await Library.read(route, query: query)
            guard !Task.isCancelled, term == text else { return }
            var items = number == 1 ? [] : list
            var seen = Set(items.map(\.slug))
            let additions = result.items.filter { !$0.slug.isEmpty && seen.insert($0.slug).inserted }
            more = !additions.isEmpty
            items.append(contentsOf: additions)
            page = number
            list = items
        } catch {
            guard !Task.isCancelled, term == text else { return }
            failed = true
        }
        loading = false
    }
}

private struct Stream: Identifiable {
    let url: URL
    let id = UUID()
}

private struct FilmScreen: View {
    let film: Film
    @Binding var saved: [Film]
    @State private var detail: Detail?
    @State private var source = 0
    @State private var failed = false
    @State private var stream: Stream?
    private var sources: [Source] {
        (detail?.episodes ?? []).filter { $0.server_data.contains { Library.stream($0.link_m3u8) != nil } }
    }
    private var pinned: Bool { saved.contains { $0.slug == film.slug } }
    private var firstURL: URL? {
        guard sources.indices.contains(source) else { return nil }
        return sources[source].server_data.compactMap { Library.stream($0.link_m3u8) }.first
    }
    var body: some View {
        ZStack {
            SceneArt(film: detail?.movie ?? film)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Headline(film: detail?.movie ?? film)
                    if let content = detail?.movie.content {
                        Text(content.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                            .font(.system(size: 31)).lineLimit(3).frame(maxWidth: 1150, alignment: .leading)
                    }
                    HStack(spacing: 35) {
                        if let url = firstURL {
                            Button { stream = Stream(url: url) } label: {
                                Label("Xem ngay", systemImage: "play.fill")
                            }.accessibilityIdentifier("play-first")
                        }
                        Button {
                            if pinned { saved.removeAll { $0.slug == film.slug } }
                            else { saved.insert(film, at: 0) }
                        } label: { Label(pinned ? "Đã lưu" : "Lưu vào tủ", systemImage: pinned ? "checkmark" : "plus") }
                        .accessibilityIdentifier(pinned ? "remove-saved" : "save-film")
                        if failed { Button("Thử tải lại") { Task { await fetch() } } }
                        else if detail == nil { ProgressView() }
                    }
                    if !sources.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 35) {
                                ForEach(sources.indices, id: \.self) { index in
                                    Button((source == index ? "✓  " : "") + (sources[index].server_name ?? "Nguồn \(index + 1)")) { source = index }
                                }
                            }.padding(24)
                        }
                        if sources.indices.contains(source) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 35)], spacing: 38) {
                                ForEach(Array(sources[source].server_data.enumerated()), id: \.offset) { index, episode in
                                    if let url = Library.stream(episode.link_m3u8) {
                                        Button { stream = Stream(url: url) } label: {
                                            Label(episode.name ?? "Tập \(index + 1)", systemImage: "play.fill").lineLimit(1)
                                        }
                                    }
                                }
                            }.padding(24)
                        }
                    } else if detail != nil { Text("Chưa có tập phát được trên Apple TV.") }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 36).padding(.vertical, 28)
            }
        }.task { await fetch() }
        .fullScreenCover(item: $stream) { item in TVPlayer(url: item.url).ignoresSafeArea() }
    }
    @MainActor private func fetch() async {
        failed = false
        do { detail = try await Library.read("movie/" + film.slug) }
        catch { if !Task.isCancelled { failed = true } }
    }
}

private struct TVPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(url: url)
        controller.player?.play()
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}
