import SwiftUI

@MainActor
struct MusicLyricsButton: View {
    let track: AppleTrack
    @ObservedObject var music: MusicSession
    @Environment(\.scenePhase) private var phase
    @State private var clock: TimeInterval?
    @State private var presented = false
    @State private var sheetSource: MusicCueSheet?
    @State private var lines: [LRCLine] = []
    @State private var loading = true
    @State private var lookupFailed = false
    @State private var retry = 0
    private var english: Bool { AppPreferences.shared.uiLanguage == "en" }
    private var label: String { english ? "Lyrics" : "Lời bài hát" }

    var body: some View {
        Button(action: { presented.toggle() }) {
            Label(label, systemImage: "quote.bubble.fill").font(.caption.bold()).lineLimit(1).fixedSize()
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(Text(label))
        if presented {
            sheet.task(id: "\(track.id):\(retry)") { await load() }
        }
    }

    private func load() async {
        loading = true
        lookupFailed = false
        lines = []
        sheetSource = nil
        do {
            let recording = try await AppleCatalog.recording(track)
            try Task.checkCancellation()
            guard let duration = recording.duration,
                  let query = TimedLyricsService.Query(artist: recording.artist, title: recording.title, duration: duration)
            else { throw AppleCatalog.Failure.unavailable }
            let preferred = try? await MusicCueSheet.fetch(id: recording.lyricsID, token: AppState.shared.token)
            try Task.checkCancellation()
            let result = preferred?.lines(duration: duration) ?? []
            if result.isEmpty {
                let fallback = try await TimedLyricsService.shared.lookup(query)
                try Task.checkCancellation()
                lines = fallback
            } else {
                sheetSource = preferred
                lines = result
            }
        } catch {
            guard !Task.isCancelled else { return }
            lookupFailed = true
        }
        loading = false
    }

    private func followSong() async {
        clock = nil
        guard phase == .active, music.videoID != nil else { return }
        while !Task.isCancelled, music.mode == .song, music.current?.id == track.id {
            let time = await music.songTime()
            guard !Task.isCancelled else { return }
            if let time { clock = time }
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
        }
    }

    private var sheet: some View {
        VStack(spacing: 12) {
            if !lines.isEmpty {
                VStack(spacing: 0) {
                    if let clock {
                        SyncedLyricsView(lines: lines, currentTime: clock, onSeek: { music.seekSong($0) })
                            .environment(\.locale, Locale(identifier: english ? "en" : "vi"))
                            .frame(height: 320)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(lines) { line in
                                Text(line.text).font(.title3.bold())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.padding(.vertical)
                    }
                }
                .task(id: "\(music.videoID ?? ""):\(phase == .active)") { await followSong() }
                HStack(spacing: 8) {
                    if let sheetSource {
                        Text(sheetSource.source)
                        ForEach(sheetSource.credits, id: \.self) { credit in Link(credit.name, destination: credit.url) }
                    } else {
                        Link("LRCLIB", destination: URL(string: "https://lrclib.net")!)
                    }
                }.font(.caption)
            } else {
                Spacer()
                if loading {
                    ProgressView(english ? "Looking for lyrics…" : "Đang tìm lời bài hát…")
                } else if lookupFailed {
                    Text(english ? "Can’t load lyrics right now." : "Chưa tải được lời bài hát.")
                    Button(english ? "Retry" : "Thử lại") { retry += 1 }.buttonStyle(.bordered)
                } else {
                    Text(english ? "No lyrics for this recording." : "Chưa có lời cho bản thu này.")
                }
                Spacer()
            }
        }
        .padding(20)
    }
}
