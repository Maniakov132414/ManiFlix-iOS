import SwiftUI
import Combine

@MainActor
struct MusicLyricsButton: View {
    @ObservedObject var music: MusicSession
    @State private var sheetSource: MusicCueSheet?
    @State private var presented = false
    @State private var lines: [LRCLine] = []
    @State private var live = false
    @State private var previousLine: String?
    @State private var previousPlaying = false
    @State private var errorMessage: String?
    @State private var loading = false
    @State private var lookupFailed = false
    @State private var retry = 0
    @State private var songID: String?
    private var english: Bool { AppPreferences.shared.uiLanguage == "en" }
    private var label: String { english ? "Lyrics" : "Lời bài hát" }
    private var liveLyrics: MusicLiveLyrics { MusicLiveLyrics.shared }
    private var canStartLive: Bool { !music.failed && music.elapsed < music.duration }
    private var activeID: String? {
        guard music.duration > 0, !music.failed else { return nil }
        return music.current?.id
    }
    private func activeText(at time: Double) -> String {
        guard songID == music.current?.id, let i = LRCParser.activeIndex(in: lines, at: time) else { return "" }
        return lines[i].text
    }

    var body: some View {
        Button(action: { presented = true }) {
            Label(label, systemImage: "quote.bubble.fill").font(.caption.bold()).lineLimit(1).fixedSize()
                .frame(minWidth: 44, minHeight: 44)
        }
        .disabled(music.current == nil)
        .accessibilityLabel(Text(label))
        .fullScreenCover(isPresented: $presented) { sheet }
        .task(id: "\(activeID ?? ""):\(retry)") {
            stopLive()
            errorMessage = nil
            lookupFailed = false
            sheetSource = nil
            lines = []
            songID = nil
            loading = false
            guard let id = activeID, let track = music.current,
                  let query = TimedLyricsService.Query(artist: track.artist, title: track.title, duration: music.duration) else { return }
            loading = true
            do {
                try await Task.sleep(nanoseconds: 550_000_000)
                let preferred = try? await MusicCueSheet.fetch(id: id, token: AppState.shared.token)
                try Task.checkCancellation()
                var result = preferred?.lines(duration: music.duration) ?? []
                if result.isEmpty {
                    result = try await TimedLyricsService.shared.lookup(query)
                } else {
                    sheetSource = preferred
                }
                guard !Task.isCancelled, activeID == id else { return }
                lines = result
                songID = id
            } catch {
                guard !Task.isCancelled, activeID == id else { return }
                lookupFailed = true
            }
            loading = false
        }
        .onReceive(music.$elapsed.combineLatest(music.$playing)) { values in
            updateLive(time: values.0, playing: values.1)
        }
        .onChange(of: music.current?.id) { id in
            if id == nil { presented = false }
        }
    }

    private var sheet: some View {
        ZStack {
            Color(white: 0.08).ignoresSafeArea()
            if let cover = music.current?.cover {
                MusicArtwork(url: cover, size: 430)
                    .scaleEffect(2.6).blur(radius: 58).opacity(0.52)
                    .allowsHitTesting(false)
                    .frame(width: 0, height: 0)
            }
            LinearGradient(colors: [.black.opacity(0.10), .black.opacity(0.58)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    MusicArtwork(url: music.current?.cover, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(music.current?.title ?? label).font(.headline).lineLimit(2)
                        Text(music.current?.artist ?? "").font(.subheadline).opacity(0.72).lineLimit(1)
                    }
                    Spacer()
                    Button { presented = false } label: {
                        Image(systemName: "chevron.down").frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel(english ? "Close lyrics" : "Đóng lời bài hát")
                }.padding(.horizontal, 20).padding(.top, 10)
                if !lines.isEmpty && songID == activeID {
                    SyncedLyricsView(lines: lines, currentTime: music.elapsed, onSeek: { music.seek(to: $0) })
                        .id(songID)
                        .environment(\.locale, Locale(identifier: english ? "en" : "vi"))
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.10), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    HStack(spacing: 8) {
                        if let sheetSource {
                            Text(sheetSource.source)
                            ForEach(sheetSource.credits, id: \.self) { credit in Link(credit.name, destination: credit.url) }
                        } else {
                            Link("LRCLIB", destination: URL(string: "https://lrclib.net")!)
                        }
                    }.font(.caption).foregroundColor(.white.opacity(0.72))
                    if liveLyrics.isAvailable {
                        Toggle(english ? "Show on Lock Screen" : "Hiện trên màn hình khóa",
                               isOn: Binding(get: { live }, set: setLive))
                        .disabled(!canStartLive && !live)
                        .padding(.horizontal)
                    }
                } else {
                    Spacer()
                    if loading || (music.duration == 0 && !music.failed) {
                        ProgressView(english ? "Looking for lyrics…" : "Đang tìm lời bài hát…")
                    } else if lookupFailed {
                        Text(english ? "Can’t load lyrics right now." : "Chưa tải được lời bài hát.")
                        Button(english ? "Retry" : "Thử lại") { retry += 1 }.buttonStyle(.bordered)
                    } else {
                        Text(english ? "No synced lyrics for this recording." : "Chưa có lời đồng bộ cho bản thu này.")
                            .multilineTextAlignment(.center).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                if let errorMessage { Text(verbatim: errorMessage).font(.callout).foregroundColor(.red) }
                MusicTransport(music: music, expanded: true)
                    .padding(.horizontal, 24).padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
        .foregroundColor(.white)
        .tint(.white)
    }

    private func setLive(_ enabled: Bool) {
        guard enabled, canStartLive, let track = music.current else { stopLive(); return }
        live = liveLyrics.begin(trackID: track.id, title: track.title, artist: track.artist,
                                userLyrics: activeText(at: music.elapsed), isPlaying: music.playing, optedIn: true,
                                hasUserLyrics: !lines.isEmpty)
        if live { errorMessage = nil }
        else { errorMessage = english ? "Live Activity unavailable." : "Không thể bật Hoạt động trực tiếp." }
    }

    private func updateLive(time: Double, playing: Bool) {
        guard live, let id = music.current?.id else { return }
        guard !music.failed, music.duration == 0 || time < music.duration else { stopLive(); return }
        let line = activeText(at: time)
        guard previousLine != line || previousPlaying != playing else { return }
        previousLine = line
        previousPlaying = playing
        guard liveLyrics.isActive(trackID: id) else { live = false; return }
        liveLyrics.update(trackID: id, userLyrics: line, isPlaying: playing)
    }

    private func stopLive() {
        previousLine = nil
        if live { liveLyrics.end() }
        live = false
    }
}
