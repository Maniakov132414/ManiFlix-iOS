import SwiftUI

@MainActor
struct MusicLyricsButton: View {
    let track: AppleTrack
    @State private var presented = false
    @State private var sheetSource: MusicCueSheet?
    @State private var lines: [LRCLine] = []
    @State private var loading = true
    @State private var lookupFailed = false
    @State private var retry = 0
    private var english: Bool { AppPreferences.shared.uiLanguage == "en" }
    private var label: String { english ? "Lyrics" : "Lời bài hát" }

    var body: some View {
        Button(action: { presented = true }) {
            Label(label, systemImage: "quote.bubble.fill").font(.caption.bold()).lineLimit(1).fixedSize()
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(Text(label))
        .sheet(isPresented: $presented) {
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

    private var sheet: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MusicArtwork(url: track.cover, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title).font(.headline).lineLimit(2)
                    Text(track.artist).font(.subheadline).opacity(0.72).lineLimit(1)
                }
                Spacer()
                Button { presented = false } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(english ? "Close lyrics" : "Đóng lời bài hát")
            }
            if !lines.isEmpty {
                // The official web player does not expose a playback clock.
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(lines) { line in
                            Text(line.text).font(.title2.bold())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }.padding(.vertical)
                }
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
