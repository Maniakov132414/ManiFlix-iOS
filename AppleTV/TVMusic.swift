import SwiftUI
import AVKit
import Combine

private struct Song: Identifiable, Codable {
    let id: String
    let title: String
    let artist: String
    let cover: URL?
    let duration: Double?
    init(_ track: AppleTrack) {
        id = track.id
        title = track.title
        artist = track.artist
        cover = track.cover.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "100x100bb", with: "900x900bb")) }
        duration = track.duration
    }
}

private struct ListeningState: Codable {
    var queue: [Song] = []
    var index = 0
    var seconds = 0.0
    var liked: [Song] = []
    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
}

@MainActor
private final class Deck: ObservableObject {
    @Published var state = (try? JSONDecoder().decode(ListeningState.self, from: UserDefaults.standard.data(forKey: "music.v1") ?? Data())) ?? ListeningState()
    @Published var playing = false
    @Published var failed = false
    @Published var duration = 0.0
    @Published var lyrics = [LRCLine]()
    @Published var expanded = false
    let player = AVPlayer()
    private var observer: Any?
    private var cues: Task<Void, Never>?
    private var lastSave = 0.0

    func save() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: "music.v1")
            lastSave = state.seconds
        }
    }

    func stop() {
        save()
        player.pause()
        playing = false
        cues?.cancel()
        if let observer { player.removeTimeObserver(observer); self.observer = nil }
        player.replaceCurrentItem(with: nil)
    }

    func load(_ list: [Song], _ index: Int, at seconds: Double = 0, play: Bool = true) {
        guard list.indices.contains(index), Int64(list[index].id) != nil,
              let url = URL(string: "https://phim.maniakov.bond/api/music/audio?id=apple%3A" + list[index].id) else { return }
        stop()
        let track = list[index]
        state.queue = list
        state.index = index
        state.seconds = seconds
        failed = false
        lyrics = []
        duration = track.duration ?? 0
        save()
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        if seconds > 0 { player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 12), queue: .main) { [weak self, weak item] t in
            Task { @MainActor in
                guard let self, let item, self.player.currentItem === item, t.seconds.isFinite else { return }
                if item.duration.seconds.isFinite { self.duration = item.duration.seconds }
                self.state.seconds = max(0, t.seconds)
                if abs(self.lastSave - t.seconds) >= 3 { self.save() }
            }
        }
        if play { player.play(); playing = true }
        cues = Task {
            let lines = await Self.loadLyrics(track, duration: self.duration)
            if !Task.isCancelled { self.lyrics = lines }
        }
    }

    private static func loadLyrics(_ song: Song, duration: Double) async -> [LRCLine] {
        do {
            let host = "https://phim.maniakov.bond/api/music/"
            _ = try await URLSession.shared.data(from: URL(string: host + "providers")!)
            var request = URLRequest(url: URL(string: host + "lyrics")!, timeoutInterval: 6)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(["id": "apple:" + song.id, "catalog": "spicy"])
            let (data, _) = try await URLSession.shared.data(for: request)
            if data.count < 512_000, let sheet = try? JSONDecoder().decode(MusicCueSheet.self, from: data) {
                let rows = sheet.lines(duration: duration > 0 ? duration : 3600)
                if !rows.isEmpty { return rows }
            }
        } catch {}
        guard !Task.isCancelled, let query = TimedLyricsService.Query(artist: song.artist, title: song.title, duration: duration) else { return [] }
        return (try? await TimedLyricsService.shared.lookup(query)) ?? []
    }

    func step(_ delta: Int) {
        load(state.queue, state.index + delta)
    }
    func toggle() {
        if failed || player.currentItem == nil { load(state.queue, state.index, at: state.seconds); return }
        if playing { player.pause(); save() }
        else {
            if duration > 0 && state.seconds >= duration - 0.15 { seek(0) }
            player.play()
        }
        playing.toggle()
    }
    func seek(_ value: Double) {
        player.seek(to: CMTime(seconds: max(0, min(duration, value)), preferredTimescale: 600))
    }
    func finish(_ item: Any?) {
        guard let item = item as? AVPlayerItem, player.currentItem === item else { return }
        if state.index + 1 < state.queue.count { step(1) }
        else { playing = false; seek(0); state.seconds = 0; save() }
    }
}

private struct Cover: View {
    let song: Song
    let size: CGFloat
    var body: some View {
        AsyncImage(url: song.cover) { image in image.resizable().scaledToFill() }
        placeholder: { ZStack { Color(white: 0.14); Image(systemName: "music.note") } }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.055, style: .continuous))
    }
}

private struct LyricText: View {
    let row: LRCLine
    let time: Double
    let active: Bool
    var body: some View {
        Group {
            if active && !row.words.isEmpty {
                row.words.enumerated().reduce(Text("")) { result, pair in
                    result + Text(pair.element.text)
                        .foregroundColor(pair.element.start <= time ? .white : .white.opacity(0.52))
                        .baselineOffset(row.activeWord(at: time) == pair.offset ? 5 : 0)
                }
            } else {
                Text(row.text).foregroundColor(active ? .white : .white.opacity(0.52))
            }
        }
        .font(.system(size: 46, weight: .bold))
        .multilineTextAlignment(.leading)
        .shadow(color: .white.opacity(active ? 0.24 : 0), radius: 11)
        .animation(.easeInOut(duration: 0.2), value: row.activeWord(at: time))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
struct TVMusic: View {
    @StateObject private var deck = Deck()
    @State private var songs = [Song]()
    @State private var query = ""
    @State private var section = 0
    @State private var loading = true
    @State private var loadError = false
    @State private var showLyrics = true
    @Environment(\.scenePhase) private var phase

    private var list: [Song] { section == 1 ? deck.state.liked : section == 2 ? deck.state.queue : songs }
    var body: some View {
        ZStack {
            Color(white: 0.045).ignoresSafeArea()
            if deck.expanded, let song = deck.state.current {
                player(song).transition(.opacity)
            } else {
                catalog
            }
        }
        .animation(.easeInOut(duration: 0.32), value: deck.expanded)
        .task(id: query) {
            loading = true
            loadError = false
            do {
                if !query.isEmpty { try await Task.sleep(for: .milliseconds(270)) }
                let result = try await AppleCatalog.fetch(query)
                try Task.checkCancellation()
                songs = result.map(Song.init)
            } catch { if !Task.isCancelled { loadError = true; songs = [] } }
            if !Task.isCancelled { loading = false }
        }
        .onAppear {
            if deck.state.current != nil && deck.player.currentItem == nil {
                deck.load(deck.state.queue, deck.state.index, at: deck.state.seconds, play: false)
            }
        }
        .onDisappear { deck.stop() }
        .onChange(of: phase) { _, value in if value != .active { deck.save() } }
        .onPlayPauseCommand { deck.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { deck.finish($0.object) }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === deck.player.currentItem { deck.failed = true; deck.playing = false }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            if deck.player.currentItem?.status == .failed { deck.failed = true; deck.playing = false }
        }
    }

    private var catalog: some View {
        VStack(spacing: 24) {
            HStack(spacing: 30) {
                Text("Nhạc").font(.largeTitle.bold())
                TextField("Bài hát hoặc nghệ sĩ", text: $query).frame(width: 540)
                    .onChange(of: query) { _, _ in section = 0 }
                Spacer()
                ForEach(0..<3, id: \.self) { i in
                    Button(["Top 100", "Yêu thích", "Hàng đợi"][i]) { section = i }
                        .opacity(section == i ? 1 : 0.67)
                }
            }
            if list.isEmpty {
                Spacer()
                if section == 0 && loading { ProgressView() }
                else { Text(section == 0 && loadError ? "Không thể tải danh sách" : "Chưa có bài hát").foregroundStyle(.secondary) }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 42), count: 5), spacing: 42) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, song in
                            Button {
                                deck.load(list, i)
                                deck.expanded = true
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Cover(song: song, size: 270)
                                    Text(song.title).font(.system(size: 28, weight: .semibold))
                                    Text(song.artist).font(.system(size: 24)).foregroundStyle(.secondary)
                                }.lineLimit(1).frame(width: 270, alignment: .leading)
                            }.buttonStyle(.plain).accessibilityIdentifier("song-" + song.id)
                        }
                    }.padding(32)
                }
            }
            if let song = deck.state.current {
                HStack(spacing: 28) {
                    Button { deck.expanded = true } label: {
                        HStack { Cover(song: song, size: 74); Text(song.title); Text(song.artist).foregroundStyle(.secondary) }
                            .lineLimit(1)
                    }.buttonStyle(.plain).accessibilityIdentifier("mini-song")
                    Spacer()
                    controls
                }.padding(22).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30))
            }
        }.padding(.top, 32)
    }

    private var controls: some View {
        HStack(spacing: 22) {
            Button { deck.step(-1) } label: { Image(systemName: "backward.end.fill") }.disabled(deck.state.index == 0)
            Button { deck.toggle() } label: { Image(systemName: deck.failed ? "arrow.clockwise" : deck.playing ? "pause.fill" : "play.fill") }
                .accessibilityIdentifier("toggle-song")
            Button { deck.step(1) } label: { Image(systemName: "forward.end.fill") }.disabled(deck.state.index + 1 >= deck.state.queue.count)
        }
    }
    private func stamp(_ n: Double) -> String { String(format: "%d:%02d", Int(n)/60, Int(n)%60) }

    private func player(_ song: Song) -> some View {
        ZStack {
            GeometryReader { g in
                Cover(song: song, size: max(g.size.width, g.size.height))
                    .frame(width: g.size.width, height: g.size.height)
                    .blur(radius: 105).overlay(Color.black.opacity(0.58))
                    .id(song.id).transition(.opacity)
            }.ignoresSafeArea().animation(.easeInOut(duration: 0.65), value: song.id)
            HStack(spacing: 110) {
                VStack(spacing: 19) {
                    Cover(song: song, size: 465).shadow(radius: 22).id(song.id)
                    Text(song.title).font(.headline).lineLimit(1)
                    Text(song.artist).foregroundStyle(.secondary).lineLimit(1)
                    HStack {
                        Text(stamp(deck.state.seconds))
                        ProgressView(value: min(deck.state.seconds, deck.duration), total: max(1, deck.duration)).tint(.white)
                        Text(stamp(deck.duration))
                    }.font(.caption).monospacedDigit()
                    HStack {
                        let liked = deck.state.liked.contains { $0.id == song.id }
                        Button {
                            if liked { deck.state.liked.removeAll { $0.id == song.id } }
                            else { deck.state.liked.append(song) }
                            deck.save()
                        } label: { Image(systemName: liked ? "heart.fill" : "heart") }
                        controls
                        Button { showLyrics.toggle() } label: { Image(systemName: "mic") }.disabled(deck.lyrics.isEmpty)
                    }
                    if deck.failed { Text("Chưa phát được bài này").font(.caption) }
                }.frame(width: 650)
                if showLyrics && !deck.lyrics.isEmpty {
                    lyricList.frame(width: 820, height: 755)
                }
            }
            VStack {
                HStack { Spacer(); Button { deck.expanded = false } label: { Image(systemName: "xmark") }.accessibilityIdentifier("collapse-song") }
                Spacer()
            }
        }.onExitCommand { deck.expanded = false }
    }
    private var lyricList: some View {
        let line = LRCParser.activeIndex(in: deck.lyrics, at: deck.state.seconds)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 35) {
                    ForEach(deck.lyrics) { row in
                        Button { deck.seek(row.start) } label: {
                            LyricText(row: row, time: deck.state.seconds, active: line == row.id)
                        }.buttonStyle(.plain).id(row.id)
                    }
                }.padding(.vertical, 190).padding(.horizontal, 28)
            }.mask(LinearGradient(colors: [.clear,.white,.white,.white,.clear], startPoint: .top, endPoint: .bottom))
            .onChange(of: line, initial: true) { _, next in
                if let next { withAnimation(.easeInOut(duration: 0.45)) { proxy.scrollTo(next, anchor: .center) } }
            }
        }
    }
}
