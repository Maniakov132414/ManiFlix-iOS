import SwiftUI

@MainActor
struct ManiFlixMusicView: View {
    private enum Shelf { case browse, favorites, queue }

    @StateObject private var music = MusicSession()
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var scheme
    @State private var shelf: Shelf = .browse
    @State private var query = ""
    @State private var term = ""
    @State private var reload = UUID()
    @State private var results: [AppleTrack] = []
    @State private var busy = true
    @State private var problem: String?
    @State private var confirmMovieStop = false
    @State private var selectedSong: AppleTrack?
    @Environment(\.scenePhase) private var phase

    private var tracks: [AppleTrack] {
        switch shelf {
        case .browse: return results
        case .favorites: return music.favorites
        case .queue: return music.queue
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Picker(prefs.tr("Danh sách", "Collection"), selection: $shelf) {
                    Text(term.isEmpty ? prefs.tr("Khám phá", "Explore") : prefs.tr("Kết quả", "Results")).tag(Shelf.browse)
                    Text(prefs.tr("Yêu thích", "Favorites")).tag(Shelf.favorites)
                    Text(prefs.tr("Hàng đợi", "Queue")).tag(Shelf.queue)
                }
                .pickerStyle(.segmented)

                HStack {
                    if shelf == .browse && term.isEmpty {
                        Text(prefs.tr("Top 100 Việt Nam", "Vietnam Top 100")).font(.title2.bold())
                    }
                    Spacer()
                    Button("Apple Music ↗") {
                        music.open(URL(string: "https://music.apple.com/vn/")!)
                    }
                    if !term.isEmpty {
                        Button(prefs.tr("Khám phá", "Explore")) {
                            query = ""
                            submit("")
                        }
                    }
                }
                .font(.footnote.weight(.medium))

                if shelf == .browse && busy {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if shelf == .browse, let problem {
                    Text(problem)
                    Button(prefs.tr("Thử lại", "Retry")) { submit(term) }
                        .buttonStyle(.bordered)
                } else if tracks.isEmpty {
                    Text(shelf == .browse
                         ? prefs.tr("Không tìm thấy bài hát.", "No songs found.")
                         : prefs.tr("Danh sách này đang trống.", "This list is empty."))
                        .foregroundColor(ManiFlixTheme.secondaryText(scheme))
                        .padding(.vertical)
                } else {
                    if shelf == .browse && term.isEmpty, let top = tracks.first {
                        featured(top)
                    }
                    ForEach(tracks) { track in row(track) }
                }
                credits
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            if let track = music.current {
                MusicControls(music: music, track: track)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
        }
        .foregroundColor(ManiFlixTheme.primaryText(scheme))
        .background(ManiFlixTheme.background(scheme: scheme).ignoresSafeArea())
        .tint(prefs.currentAccentColor)
        .navigationTitle(prefs.tr("Nghe nhạc", "Music"))
        .onChange(of: phase) { next in
            if next == .background && !prefs.lockScreenBackgroundPlayback { music.pause() }
        }
        .alert(prefs.tr("Dừng phim để nghe nhạc?", "Stop the movie to play music?"), isPresented: $confirmMovieStop) {
            Button(prefs.tr("Nghe nhạc", "Play music")) {
                guard let track = selectedSong else { return }
                AppState.shared.stopPlaybackCompletely()
                music.select(track, from: tracks)
                selectedSong = nil
            }
            Button(prefs.tr("Hủy", "Cancel"), role: .cancel) { selectedSong = nil }
        }
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: prefs.tr("Bài hát hoặc nghệ sĩ", "Track or artist"))
        .onSubmit(of: .search) { submit(query) }
        .onChange(of: query) { value in
            if value.isEmpty && !term.isEmpty { submit("") }
        }
        .task(id: reload) { await load() }
        .onDisappear {
            music.close()
            results = []
            query = ""
            term = ""
            problem = nil
            shelf = .browse
        }
    }

    private func playSelection(_ track: AppleTrack) {
        if AppState.shared.activeEngine != nil {
            selectedSong = track
            confirmMovieStop = true
        } else {
            music.select(track, from: tracks)
        }
    }

    private func featured(_ track: AppleTrack) -> some View {
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text(prefs.tr("NỔI BẬT", "FEATURED")).font(.caption2.bold()).tracking(1)
                Text(track.title).font(.title3.bold()).lineLimit(3)
                Text(track.artist).font(.subheadline).foregroundColor(.white.opacity(0.84)).lineLimit(2)
                Button {
                    playSelection(track)
                } label: {
                    Label("Apple Music", systemImage: "music.note").font(.callout.bold())
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .padding(.top, 5)
            }
            Spacer(minLength: 0)
            MusicArtwork(url: track.cover, size: 100)
        }
        .padding(18).foregroundColor(.white)
        .background(LinearGradient(colors: [prefs.currentAccentColor.opacity(0.39), Color.black.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .background(Color(white: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func submit(_ raw: String) {
        term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        shelf = .browse
        busy = true
        reload = UUID()
    }

    private func load() async {
        let token = reload
        busy = true
        problem = nil
        defer { if token == reload { busy = false } }
        do {
            let rows = try await AppleCatalog.fetch(term)
            guard !Task.isCancelled, reload == token else { return }
            results = rows
        } catch {
            guard !Task.isCancelled, reload == token else { return }
            results = []
            if case AppleCatalog.Failure.rateLimited = error {
                problem = prefs.tr("Apple Music đang giới hạn yêu cầu. Hãy thử lại sau.", "Apple Music is rate limiting requests. Try again later.")
            } else {
                problem = prefs.tr("Không tải được nhạc từ Apple Music. Kiểm tra kết nối mạng.", "Couldn’t reach Apple Music. Check your connection.")
            }
        }
    }

    private func row(_ track: AppleTrack) -> some View {
        let selected = music.current?.id == track.id
        let saved = music.favorites.contains { $0.id == track.id }
        let queued = music.queue.contains { $0.id == track.id }
        return HStack(spacing: 4) {
            Button {
                playSelection(track)
            } label: {
                HStack(spacing: 12) {
                    MusicArtwork(url: track.cover)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(selected ? prefs.currentAccentColor : ManiFlixTheme.primaryText(scheme))
                            .lineLimit(2)
                        Text(track.artist).font(.caption).lineLimit(1)
                            .foregroundColor(ManiFlixTheme.secondaryText(scheme))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { music.favorite(track) } label: {
                Image(systemName: saved ? "heart.fill" : "heart")
                    .foregroundColor(saved ? prefs.currentAccentColor : ManiFlixTheme.secondaryText(scheme))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(saved ? prefs.tr("Bỏ yêu thích", "Unfavorite") : prefs.tr("Yêu thích", "Favorite"))
            Menu {
                if !queued {
                    Button(prefs.tr("Thêm vào hàng đợi", "Add to queue")) { music.enqueue(track) }
                } else if !selected {
                    Button(prefs.tr("Xóa khỏi hàng đợi", "Remove from queue")) { music.remove(track) }
                }
                Button(prefs.tr("Mở trên Apple Music", "Open on Apple Music")) { music.open(track.page) }
                Button(prefs.tr("Tìm MV trên YouTube", "Find MV on YouTube")) { music.open(track.videoSearch) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }
            .accessibilityLabel(prefs.tr("Tùy chọn", "Options"))
        }
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text(prefs.tr(
                "Yêu thích và hàng đợi chỉ lưu trong phiên. Apple nhận từ khóa tìm kiếm và quản lý việc phát nhạc. Khi bạn chọn tìm MV, YouTube nhận tên bài và nghệ sĩ. Khi bạn mở lời bài hát, ManiFlix dùng mã bài Apple để tìm lời nếu bạn đăng nhập. Nếu cần, ứng dụng gửi tên bài, nghệ sĩ và thời lượng đến LRCLIB.",
                "Favorites and queue last for this session. Apple receives searches and controls playback. YouTube receives the title and artist when you search for a video. When you open lyrics while signed in, ManiFlix receives the Apple song ID. If needed, the app sends the title, artist and duration to LRCLIB."
            ))
            Link(prefs.tr("Quyền riêng tư của Apple", "Apple Privacy"), destination: URL(string: "https://www.apple.com/privacy/")!)
        }
        .font(.footnote)
        .foregroundColor(ManiFlixTheme.secondaryText(scheme))
        .padding(.vertical)
    }
}

struct MusicArtwork: View {
    let url: URL?
    var size: CGFloat = 52
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url, let data = try? await AppleCatalog.artwork(url), !Task.isCancelled else { return }
            image = UIImage(data: data)
        }
    }
}

@MainActor
private struct MusicControls: View {
    @ObservedObject var music: MusicSession
    let track: AppleTrack
    @ObservedObject private var prefs = AppPreferences.shared

    var body: some View {
        VStack(spacing: 4) {
            if music.unavailable {
                Text(prefs.tr("Không tải được trình phát. Mở bài trên Apple Music.", "Player unavailable. Open this song on Apple Music."))
                    .font(.callout)
            } else {
                AppleMusicPlayer(player: music.player)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            HStack {
                Button { music.open(track.page) } label: {
                    Label("Apple Music", systemImage: "arrow.up.right")
                }
                Spacer()
                Button { music.open(track.videoSearch) } label: {
                    Label(prefs.tr("Tìm MV YouTube", "Find YouTube MV"), systemImage: "play.rectangle")
                }
            }
            .font(.subheadline.bold())
            .frame(minHeight: 44)
            HStack {
                Button { music.step(-1) } label: {
                    Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                }
                .disabled(!music.canGoBack)
                .accessibilityLabel(prefs.tr("Bài trước", "Previous track"))
                Button { music.step(1) } label: {
                    Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                }
                .disabled(!music.canAdvance)
                .accessibilityLabel(prefs.tr("Bài tiếp", "Next track"))
                Spacer()
                MusicLyricsButton(track: track)
                Spacer()
                Button { music.close() } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel(prefs.tr("Đóng trình phát", "Close player"))
            }
            Text("Provided courtesy of Apple Music").font(.caption2).foregroundColor(.secondary)
        }
        .padding(12)
        .adaptiveGlassCard(cornerRadius: 18)
    }
}
