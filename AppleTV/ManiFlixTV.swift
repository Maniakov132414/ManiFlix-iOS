import SwiftUI
import AVKit

@main
struct ManiFlixTV: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-verifyMusic") {
                TVMusic().preferredColorScheme(.dark)
            } else { Cinema().preferredColorScheme(.dark) }
            #else
            Cinema().preferredColorScheme(.dark)
            #endif
        }
    }
}

private enum SectionTV: String, CaseIterable {
    case discover = "Khám phá", movies = "Phim lẻ", series = "Phim bộ", anime = "Hoạt hình", saved = "Tủ phim", music = "Nhạc", search = "Tìm"
    var symbol: String {
        switch self {
        case .discover: return "sparkles.tv"
        case .movies: return "film"
        case .series: return "tv"
        case .anime: return "wand.and.stars"
        case .music: return "music.note.list"
        case .saved: return "bookmark"
        case .search: return "magnifyingglass"
        }
    }
}

private struct Cinema: View {
    @State private var selection = SectionTV.discover
    @State private var previousTab = SectionTV.discover
    @State private var saved = (try? JSONDecoder().decode([Film].self, from: UserDefaults.standard.data(forKey: "shelf") ?? Data())) ?? []
    var body: some View {
        TabView(selection: $selection) {
            ForEach(SectionTV.allCases, id: \.self) { section in
                NavigationStack {
                    if section == .music { TVMusic(onBack: { selection = previousTab }) }
                    else { Catalog(section: section, saved: $saved) }
                }
                .tabItem { Label(section.rawValue, systemImage: section.symbol) }
                .tag(section)
            }
        }
        .onChange(of: selection) { old, new in
            if new == .music && old != .music { previousTab = old }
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
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            HStack(spacing: 10) {
                Image("ManiMark").renderingMode(.original).resizable()
                    .frame(width: 54, height: 45).accessibilityHidden(true)
                Text("ManiFlix").font(.system(size: 38, weight: .bold, design: .rounded))
                    .tracking(-0.8)
            }.shadow(color: .black.opacity(0.34), radius: 6, y: 2)
            Text(film.name).font(.system(size: compact ? 68 : 78, weight: .bold))
                .lineLimit(2).minimumScaleFactor(compact ? 0.85 : 0.68)
            if let original = film.origin_name, original != film.name {
                Text(original).font(.title3).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            Text(film.caption).font(.system(size: 27, weight: .semibold)).lineLimit(1)
        }.frame(maxWidth: 1020, alignment: .leading)
    }
}

struct TVSearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .accessibilityLabel(prompt)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 26)
        .frame(height: 76)
        .background(.white.opacity(focused ? 0.22 : 0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.95 : 0.22), lineWidth: focused ? 4 : 2))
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
                    TVSearchField(prompt: "Nhập tên phim", text: $text).frame(maxWidth: 880)
                }
                if let film = featured {
                    Headline(film: film, compact: section == .search).id(film.slug)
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

private struct EpisodeStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 30, weight: .semibold, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.68)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 74)
            .foregroundStyle(focused ? Color.black : Color.white)
            .background(focused ? Color.white : Color.white.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : focused ? 1.07 : 1)
            .animation(.easeOut(duration: 0.16), value: focused)
    }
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
            VStack(alignment: .leading, spacing: 20) {
                    Headline(film: detail?.movie ?? film, compact: true)
                    if let content = detail?.movie.content {
                        Text(content.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                            .font(.system(size: 31)).lineLimit(2).frame(maxWidth: 1190, alignment: .leading)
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
                    if sources.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 24) {
                                ForEach(sources.indices, id: \.self) { index in
                                    Button((source == index ? "✓  " : "") + (sources[index].server_name ?? "Nguồn \(index + 1)")) { source = index }
                                }
                            }.padding(.vertical, 12).padding(.horizontal, 14)
                        }
                    }
                    if sources.indices.contains(source), sources[source].server_data.count > 1 {
                        let episodes = sources[source].server_data
                        if episodes.count <= 16 {
                            episodeGrid(episodes)
                        } else {
                            ScrollView(.vertical) {
                                episodeGrid(episodes)
                            }
                            .id(source)
                        }
                    } else if sources.isEmpty && detail != nil { Text("Chưa có tập phát được trên Apple TV.") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 36).padding(.top, 16)
        }.task { await fetch() }
        .fullScreenCover(item: $stream) { item in
            TVPlayer(url: item.url)
                .ignoresSafeArea()
                .onExitCommand { stream = nil }
        }
    }
    private func episodeGrid(_ episodes: [Episode]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 8), alignment: .leading, spacing: 16) {
            ForEach(Array(episodes.enumerated()), id: \.offset) { index, episode in
                if let url = Library.stream(episode.link_m3u8) {
                    let title = episode.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    Button(title.isEmpty ? "Tập \(index + 1)" : title) {
                        stream = Stream(url: url)
                    }.buttonStyle(EpisodeStyle())
                        .accessibilityIdentifier("episode-\(index)")
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, 8)
    }
    @MainActor private func fetch() async {
        failed = false
        do { detail = try await Library.read("movie/" + film.slug) }
        catch { if !Task.isCancelled { failed = true } }
    }
}

private struct TVCaption: View {
    @ObservedObject var clock: SubtitleClock
    var body: some View {
        if !clock.text.isEmpty {
            Text(clock.text).font(.system(size: 42, weight: .medium))
                .foregroundStyle(.white).multilineTextAlignment(.center)
                .padding(8).background(.black.opacity(0.6)).padding(.bottom, 86)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct TVPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> SubtitleClock { SubtitleClock() }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(url: url)
        let clock = context.coordinator
        clock.attach(controller.player?.currentItem)
        if let overlay = controller.contentOverlayView {
            let host = UIHostingController(rootView: TVCaption(clock: clock))
            controller.addChild(host)
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            host.view.frame = overlay.bounds
            host.view.autoresizingMask = [.flexibleWidth,.flexibleHeight]
            overlay.addSubview(host.view)
            host.didMove(toParent: controller)
        }
        let menu = UIDeferredMenuElement.uncached { completion in
            let steps: [(String, Double?)] = [("Sớm hơn 0.5 s", -0.5), ("Đặt lại", nil), ("Trễ hơn 0.5 s", 0.5)]
            completion(steps.map { name, step in
                UIAction(title: name + "   ·   " + clock.label) { _ in
                    clock.set(step.map { clock.delay + $0 } ?? 0)
                }
            })
        }
        controller.transportBarCustomMenuItems = [UIMenu(title: "Độ trễ phụ đề", image: UIImage(systemName: "clock.arrow.2.circlepath"), children: [menu])]
        controller.player?.play()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-verifyPlayback") {
            Task { @MainActor [weak controller] in
                for _ in 0..<90 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard let controller, let player = controller.player else { return }
                    if player.currentTime().seconds >= 2 && controller.isReadyForDisplay {
                        controller.view.isAccessibilityElement = true
                        controller.view.accessibilityIdentifier = "video-playing"
                        return
                    }
                    if let error = player.currentItem?.error as NSError? {
                        controller.view.isAccessibilityElement = true
                        controller.view.accessibilityIdentifier = "player-error-\(error.domain)-\(error.code)"
                        return
                    }
                }
            }
        }
        #endif
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: SubtitleClock) {
        coordinator.attach(nil)
        controller.player?.pause()
        controller.player = nil
    }
}
