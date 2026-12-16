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
    @State private var global = false
    @State private var reload = UUID()
    @State private var results: [AudiusTrack] = []
    @State private var busy = true
    @State private var problem: String?
    @State private var confirmMovieStop = false
    @State private var selectedSong: AudiusTrack?
    @Environment(\.scenePhase) private var phase

    private var tracks: [AudiusTrack] {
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

                if shelf == .browse && term.isEmpty {
                    HStack {
                        Text(global ? prefs.tr("Xu hướng thế giới", "Global trending") : prefs.tr("Nhạc Việt", "Vietnamese music"))
                            .font(.title2.bold())
                        Spacer(minLength: 4)
                        Button {
                            global.toggle()
                            submit("")
                        } label: {
                            Label(global ? prefs.tr("Nhạc Việt", "Vietnamese") : prefs.tr("Thế giới", "Global"),
                                  systemImage: global ? "music.note" : "globe")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                    }
                }
                HStack {
                    Link("Powered by Audius", destination: URL(string: "https://audius.co")!)
                    Spacer()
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
                         ? prefs.tr("Chưa có bài nào được phép phát công khai.", "No public streams found.")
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
            global = false
            problem = nil
            shelf = .browse
        }
    }

    private func playSelection(_ track: AudiusTrack) {
        if AppState.shared.activeEngine != nil {
            selectedSong = track
            confirmMovieStop = true
        } else {
            music.select(track, from: tracks)
        }
    }

    private func featured(_ track: AudiusTrack) -> some View {
        let playing = music.current?.id == track.id && (music.playing || music.waiting)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text(prefs.tr("NỔI BẬT", "FEATURED")).font(.caption2.bold()).tracking(1)
                Text(track.title).font(.title3.bold()).lineLimit(3)
                Text(track.artist).font(.subheadline).foregroundColor(.white.opacity(0.84)).lineLimit(2)
                Button {
                    playSelection(track)
                } label: {
                    Label(playing ? prefs.tr("Tạm dừng", "Pause") : prefs.tr("Phát", "Play"),
                          systemImage: playing ? "pause.fill" : "play.fill").font(.callout.bold())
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
            let rows: [AudiusTrack]
            if term.isEmpty && !global {
                rows = try await AudiusCatalog.vietnamese()
            } else {
                rows = try await AudiusCatalog.fetch(term)
            }
            guard !Task.isCancelled, reload == token else { return }
            results = rows
        } catch {
            guard !Task.isCancelled, reload == token else { return }
            results = []
            if case AudiusCatalog.Failure.rateLimited = error {
                problem = prefs.tr("Audius đang giới hạn yêu cầu. Hãy thử lại sau.", "Audius is rate limiting requests. Try again later.")
            } else {
                problem = prefs.tr("Không tải được nhạc từ Audius. Kiểm tra kết nối mạng.", "Couldn’t reach Audius. Check your connection.")
            }
        }
    }

    private func row(_ track: AudiusTrack) -> some View {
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
                Link(prefs.tr("Mở trên Audius", "Open on Audius"), destination: track.page)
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
                "Yêu thích và hàng đợi chỉ lưu trong phiên nghe. Audius nhận từ khóa tìm kiếm. Khi phát nhạc, ứng dụng gửi tên bài, nghệ sĩ và thời lượng đến LRCLIB để tìm lời. Khi đăng nhập, mã bản thu được gửi đến ManiFlix để tìm lời qua Spicy Lyrics trước.",
                "Favorites and queue last for this session. Searches go to Audius. During playback, the track title, artist and duration go to LRCLIB to find lyrics. When signed in, ManiFlix first uses the recording ID for a Spicy Lyrics lookup."
            ))
            Link(prefs.tr("Điều khoản API Audius", "Audius API Terms"), destination: URL(string: "https://audius.co/documents/ApiTerms.pdf")!)
            Link(prefs.tr("Quyền riêng tư Audius", "Audius Privacy Policy"), destination: URL(string: "https://audius.co/legal/privacy-policy")!)
            Link("Open Music License", destination: URL(string: "https://openaudiofoundation.org/open-music-license.pdf")!)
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
            guard let url, let data = try? await AudiusCatalog.artwork(url), !Task.isCancelled else { return }
            image = UIImage(data: data)
        }
    }
}

@MainActor
private struct MusicControls: View {
    @ObservedObject var music: MusicSession
    let track: AudiusTrack
    @ObservedObject private var prefs = AppPreferences.shared

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                MusicArtwork(url: track.cover)
                Link(destination: track.page) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline.bold()).lineLimit(1)
                        Text(track.artist + " · Audius ↗").font(.caption).lineLimit(1)
                    }
                }
                Spacer()
                MusicLyricsButton(music: music)
            }
            MusicTransport(music: music)
        }
        .padding(12)
        .adaptiveGlassCard(cornerRadius: 18)
    }
}

@MainActor
struct MusicTransport: View {
    @ObservedObject var music: MusicSession
    var expanded = false
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var dragging: Double?

    var body: some View {
        VStack(spacing: expanded ? 10 : 4) {
            if music.failed {
                Text(prefs.tr("Không phát được bài này. Nhấn để thử lại.", "Playback failed. Tap retry."))
                    .font(.caption)
            } else {
                HStack {
                    Text(time(dragging ?? music.elapsed)).fixedSize()
                    Slider(value: Binding(
                        get: { min(dragging ?? music.elapsed, max(1, music.duration)) },
                        set: { dragging = $0 }
                    ), in: 0...max(1, music.duration), onEditingChanged: { editing in
                        if !editing, let target = dragging {
                            music.seek(to: target)
                            dragging = nil
                        }
                    })
                    .disabled(music.duration <= 0)
                    .accessibilityLabel(prefs.tr("Vị trí phát", "Playback position"))
                    Text(time(music.duration)).fixedSize()
                }
                .font(.caption.monospacedDigit())
            }

            HStack(spacing: 30) {
                Button { music.step(-1) } label: {
                    Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                }
                .disabled(!music.canGoBack)
                .accessibilityLabel(prefs.tr("Bài trước", "Previous track"))
                Button { music.toggle() } label: {
                    ZStack {
                        if music.waiting { ProgressView() }
                        else {
                            Image(systemName: music.failed ? "arrow.clockwise" : (music.playing ? "pause.circle.fill" : "play.circle.fill"))
                                .font(.system(size: expanded ? 54 : 38))
                        }
                    }
                    .frame(width: expanded ? 58 : 44, height: expanded ? 58 : 44)
                }
                .accessibilityLabel(music.failed ? prefs.tr("Thử lại", "Retry") :
                    (music.playing || music.waiting ? prefs.tr("Tạm dừng", "Pause") : prefs.tr("Phát", "Play")))
                Button { music.step(1) } label: {
                    Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                }
                .disabled(!music.canAdvance)
                .accessibilityLabel(prefs.tr("Bài tiếp", "Next track"))
            }
            .font(expanded ? .title2 : .title3)
        }
        .onChange(of: music.current?.id) { _ in dragging = nil }
    }

    private func time(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
