import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct MusicLyricsButton: View {
    @ObservedObject var music: MusicSession
    @State private var presented = false
    @State private var choosingFile = false
    @State private var importingFor: String?
    @State private var lines: [LRCLine] = []
    @State private var revision = UUID()
    @State private var live = false
    @State private var errorMessage: String?

    private var english: Bool { AppPreferences.shared.uiLanguage == "en" }
    private var label: String { english ? "Lyrics" : "Lời bài hát" }
    private var liveLyrics: MusicLiveLyrics { MusicLiveLyrics.shared }
    private var canStartLive: Bool {
        !music.failed && (music.duration == 0 || music.elapsed < music.duration)
    }
    private func activeText(at time: Double) -> String {
        guard let i = LRCParser.activeIndex(in: lines, at: time) else { return "" }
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
        .onChange(of: music.current?.id) { _ in
            stopLive()
            lines = []
            revision = UUID()
            errorMessage = nil
            importingFor = nil
            if music.current == nil { presented = false }
        }
        // Playback publishes even when the locked display isn't redrawing SwiftUI.
        .onReceive(music.$elapsed.combineLatest(music.$playing)) { values in
            updateLive(time: values.0, playing: values.1)
        }
        .onChange(of: music.failed) { failed in if failed { stopLive() } }
    }

    private var sheet: some View {
        NavigationView {
            VStack(spacing: 12) {
                if let title = music.current?.title {
                    Text(verbatim: title).font(.headline).lineLimit(2)
                }
                if lines.isEmpty {
                    Spacer()
                    Image(systemName: "doc.text").font(.largeTitle).foregroundColor(.accentColor)
                    Text(english
                         ? "Choose a timed .lrc file for this track. Lyrics stay on this device until the track changes."
                         : "Chọn tệp .lrc có mốc thời gian cho bài này. Lời chỉ được giữ trên thiết bị đến khi đổi bài.")
                        .multilineTextAlignment(.center).foregroundColor(.secondary)
                        .padding(.horizontal, 24)
                    Spacer()
                } else {
                    SyncedLyricsView(lines: lines, currentTime: music.elapsed, onSeek: { music.seek(to: $0) })
                        .id(revision)
                        .environment(\.locale, Locale(identifier: english ? "en" : "vi"))
                    if liveLyrics.isAvailable {
                        Toggle(english ? "Show on Lock Screen" : "Hiện trên màn hình khóa",
                               isOn: Binding(get: { live }, set: setLive))
                        .disabled(!canStartLive && !live)
                        .padding(.horizontal)
                    }
                }
                if let error = errorMessage {
                    Text(verbatim: error).font(.callout).foregroundColor(.red).padding(.horizontal)
                }
                Button(action: {
                    importingFor = music.current?.id
                    choosingFile = true
                }) {
                    Label(english ? "Choose .lrc file" : "Chọn tệp .lrc", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .padding(.bottom)
            }
            .padding(.top, 8)
            .navigationTitle(label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(english ? "Done" : "Xong") { presented = false }
                }
            }
            .fileImporter(isPresented: $choosingFile,
                          allowedContentTypes: [UTType(filenameExtension: "lrc") ?? .data, .plainText],
                          onCompletion: importFile)
        }
        .navigationViewStyle(.stack)
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard let trackID = importingFor, trackID == music.current?.id else { return }
        let token = UUID()
        revision = token
        errorMessage = nil
        Task {
            do {
                let url = try result.get()
                let parsed = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    return try LRCParser.parse(data: file.read(upToCount: LRCParser.byteLimit + 1) ?? Data())
                }.value
                guard revision == token, music.current?.id == trackID else { return }
                stopLive()
                lines = parsed
                revision = UUID()
            } catch {
                guard revision == token, music.current?.id == trackID else { return }
                errorMessage = english
                    ? "Could not open lyrics. Choose a timed UTF-8 or UTF-16 LRC file up to 1 MB."
                    : "Không đọc được lời. Chọn tệp LRC có mốc thời gian, mã hóa UTF-8 hoặc UTF-16, tối đa 1 MB."
            }
        }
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
        guard liveLyrics.isActive(trackID: id) else { live = false; return }
        liveLyrics.update(trackID: id, userLyrics: activeText(at: time), isPlaying: playing)
    }

    private func stopLive() {
        if live { liveLyrics.end() }
        live = false
    }
}
