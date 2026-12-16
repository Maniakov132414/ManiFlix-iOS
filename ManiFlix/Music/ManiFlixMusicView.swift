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
                    Text("Apple Music").foregroundColor(.secondary)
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
        .sheet(isPresented: Binding(get: { music.current != nil }, set: { showing in
            if !showing { music.close() }
        })) {
            MusicControls(music: music)
        }
        .foregroundColor(ManiFlixTheme.primaryText(scheme))
        .background(ManiFlixTheme.background(scheme: scheme).ignoresSafeArea())
        .tint(prefs.currentAccentColor)
        .navigationTitle(prefs.tr("Nghe nhạc", "Music"))
        .onChange(of: phase) { next in
            if next != .active { music.pause() }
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
                    Label(prefs.tr("Chọn bài", "Select song"), systemImage: "music.note").font(.callout.bold())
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
                Button(prefs.tr("Tìm trên YouTube Music", "Find on YouTube Music")) { music.open(track.songSearch) }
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
                "Yêu thích và hàng đợi chỉ lưu trong phiên. Apple cung cấp bảng xếp hạng, tìm kiếm và ảnh bìa. ManiFlix dùng mã bài để tìm video và lời bài hát. Khi cần, ứng dụng gửi mã bài đến BiniLink để tìm bản nhạc. Video phát qua YouTube. Khi cần, ứng dụng gửi tên bài, nghệ sĩ và thời lượng đến LRCLIB để tìm lời.",
                "Favorites and queue last for this session. Apple provides charts, search and artwork. ManiFlix uses the song ID to find videos and lyrics. If needed, the app sends this ID to BiniLink to find the song. Videos play on YouTube. If needed, the app sends the title, artist and duration to LRCLIB for lyrics."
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
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var link = ""
    @State private var invalid = false
    @State private var showingLyrics = false
    @FocusState private var editing: Bool
    @Environment(\.verticalSizeClass) private var sizeClass

    var body: some View {
        VStack(spacing: 10) {
            if let track = music.current {
                header
                if sizeClass == .compact {
                    HStack {
                        screen(track)
                        details(track)
                    }
                } else {
                    screen(track)
                    details(track)
                }
            }
        }
        .padding(16)
        .background(Color(white: 0.07).ignoresSafeArea())
        .foregroundColor(.white)
        .preferredColorScheme(.dark)
        .tint(prefs.currentAccentColor)
        .task(id: "\(music.current?.id ?? ""):\(music.requestedMode.rawValue)") {
            resetField()
            if let track = music.current { await music.resolve(track) }
        }
        .onDisappear { music.pause() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            tab(.song, title: prefs.tr("Bài hát", "Song"))
            tab(.mv, title: "MV")
            Spacer()
            Button { music.close() } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel(prefs.tr("Đóng trình phát", "Close player"))
        }
    }

    private func tab(_ mode: MusicSession.Mode, title: String) -> some View {
        Button {
            resetField()
            music.choose(mode)
        } label: {
            Text(title).font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 7)
                .foregroundColor(music.mode == mode ? .black : .white)
                .background(music.mode == mode ? Color.white : Color.white.opacity(0.14), in: Capsule())
                .frame(minHeight: 44)
        }
        .accessibilityAddTraits(music.mode == mode ? .isSelected : [])
    }

    @ViewBuilder
    private func screen(_ track: AppleTrack) -> some View {
        if music.videoID != nil {
            MusicYouTubePlayer(player: music.player)
                .frame(minWidth: 200, maxWidth: .infinity, minHeight: 200, maxHeight: sizeClass == .compact ? 220 : (music.mode == .mv ? 360 : 240))
                .layoutPriority(1)
        } else if music.resolving {
            ProgressView(prefs.tr("Đang tìm trên YouTube…", "Searching YouTube…"))
                .frame(maxWidth: .infinity, minHeight: 88)
        } else {
            Text(music.mode == .song
                 ? prefs.tr("Chưa tìm thấy bản nhạc. Dán liên kết YouTube của bài hát.", "No song found. Paste a YouTube song link.")
                 : prefs.tr("Chưa tìm thấy MV. Dán liên kết YouTube của MV.", "No MV found. Paste a YouTube video link."))
                .font(.callout).multilineTextAlignment(.center)
                .padding(12).frame(maxWidth: .infinity)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func details(_ track: AppleTrack) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                if music.requestedMode != music.mode {
                    if music.resolving {
                        ProgressView(prefs.tr("Đang tìm nguồn khác…", "Looking for another source…"))
                    } else {
                        Text(music.requestedMode == .mv
                             ? prefs.tr("Chưa có MV. Bài hát vẫn mở. Dán liên kết MV để chuyển.", "No MV found. The song stays open. Paste an MV link to switch.")
                             : prefs.tr("Chưa có bản nhạc. MV vẫn mở. Dán liên kết bài hát để chuyển.", "No song found. The MV stays open. Paste a song link to switch."))
                            .font(.callout).multilineTextAlignment(.center)
                    }
                }
                if music.mode == .song {
                    AlbumPanel(track: track).id(track.id)
                } else {
                    Text(track.title).font(.headline)
                    Text(track.artist).font(.subheadline).foregroundColor(.secondary)
                }
                HStack(spacing: 14) {
                    Button { music.step(-1) } label: {
                        Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                    }
                    .disabled(!music.canGoBack)
                    .accessibilityLabel(prefs.tr("Bài trước", "Previous track"))
                    let direct = music.requestedMode == music.mode
                        ? MusicVideoIDs.watchURL(music.videoID, mv: music.mode == .mv) : nil
                    Button {
                        music.open(direct ?? (music.requestedMode == .song ? track.songSearch : track.videoSearch))
                    } label: {
                        Label(music.requestedMode == .song ? "YouTube Music" : "YouTube",
                              systemImage: direct == nil ? "magnifyingglass" : "arrow.up.right.square")
                            .font(.subheadline.bold()).frame(minHeight: 44)
                    }
                    Button { music.step(1) } label: {
                        Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                    }
                    .disabled(!music.canAdvance)
                    .accessibilityLabel(prefs.tr("Bài tiếp", "Next track"))
                }
                if music.mode == .song {
                    MusicLyricsButton(track: track, music: music, presented: $showingLyrics).id(track.id)
                }
                HStack {
                    TextField(prefs.tr("Dán liên kết YouTube", "Paste YouTube link"), text: $link)
                        .keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder).focused($editing).onSubmit { applyLink() }
                    Button(prefs.tr("Mở", "Open")) { applyLink() }.buttonStyle(.bordered)
                }
                if invalid {
                    Text(prefs.tr("Liên kết không hợp lệ. Hãy chọn video YouTube, không dùng Shorts.",
                                  "Invalid link. Choose a YouTube video, excluding Shorts."))
                        .font(.footnote).foregroundColor(.orange)
                }
            }
        }
    }

    private func applyLink() {
        if music.paste(link) { resetField() } else { invalid = true }
    }

    private func resetField() {
        link = ""
        invalid = false
        editing = false
    }
}

private struct AlbumPanel: View {
    let track: AppleTrack
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false
    @State private var image: UIImage?

    var body: some View {
        HStack(spacing: 16) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 96, height: 96)
                    .cornerRadius(12).shadow(radius: 8)
                    .scaleEffect(drift && !reduceMotion ? 1.035 : 1)
                    .offset(y: drift && !reduceMotion ? -3 : 0)
                    .onAppear { animate() }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(track.title).font(.title3.bold()).lineLimit(3)
                Text(track.artist).font(.subheadline).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 128)
        .background {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .scaleEffect(drift && !reduceMotion ? 1.4 : 1.15)
                    .offset(x: drift && !reduceMotion ? -15 : 12)
                    .blur(radius: 24).opacity(0.55)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .task(id: track.cover) {
            guard let url = track.cover, let data = try? await AppleCatalog.artwork(url), !Task.isCancelled else { return }
            image = UIImage(data: data)
        }
        .onChange(of: reduceMotion) { _ in animate() }
    }

    private func animate() {
        if reduceMotion { drift = false }
        else { withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { drift = true } }
    }
}
