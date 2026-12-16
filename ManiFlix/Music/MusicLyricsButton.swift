import SwiftUI
import Combine

@MainActor
struct MusicLyricsButton: View {
    @ObservedObject var music: MusicSession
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
            Image(systemName: "quote.bubble")
                .frame(minWidth: 44, minHeight: 44)
        }
        .disabled(music.current == nil)
        .accessibilityLabel(Text(label))
        .sheet(isPresented: $presented) { sheet }
        .task(id: "\(activeID ?? ""):\(retry)") {
            stopLive()
            errorMessage = nil
            lookupFailed = false
            lines = []
            songID = nil
            loading = false
            guard let id = activeID, let track = music.current,
                  let query = TimedLyricsService.Query(artist: track.artist, title: track.title, duration: music.duration) else { return }
            loading = true
            do {
                try await Task.sleep(nanoseconds: 550_000_000)
                let result = try await TimedLyricsService.shared.lookup(query)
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
        NavigationView {
            VStack(spacing: 12) {
                if let title = music.current?.title { Text(verbatim: title).font(.headline).lineLimit(2) }
                if !lines.isEmpty && songID == activeID {
                    SyncedLyricsView(lines: lines, currentTime: music.elapsed, onSeek: { music.seek(to: $0) })
                        .id(songID)
                        .environment(\.locale, Locale(identifier: english ? "en" : "vi"))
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
                Link("LRCLIB", destination: URL(string: "https://lrclib.net")!).font(.caption)
            }
            .padding(.bottom, 8)
            .navigationTitle(label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button(english ? "Done" : "Xong") { presented = false }
            } }
        }
        .navigationViewStyle(.stack)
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
