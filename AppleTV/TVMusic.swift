import SwiftUI
import AVKit
import Combine

private struct Song: Identifiable, Codable {
    let id: String
    let title: String
    let artist: String
    let cover: URL?
    let duration: Double?
    var backdrop: URL? {
        guard let cover else { return nil }
        let src = cover.absoluteString.replacingOccurrences(of: #"/[0-9]+x[0-9]+bb\."#, with: "/1600x1600bb.", options: .regularExpression)
        return URL(string: src) ?? cover
    }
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
    private var player = AVPlayer()
    var presentationTime: Double {
        let t = player.currentTime().seconds
        return t.isFinite ? t : state.seconds
    }
    var hasItem: Bool { player.currentItem != nil }
    private var missedCue = false
    @Published var overlap = 0.0
    @Published var autoMix = UserDefaults.standard.object(forKey: "music.autoMix") as? Bool ?? true
    var incoming: Song? { state.queue.indices.contains(state.index+1) ? state.queue[state.index+1] : nil }
    private var preparation: Task<Void,Never>?
    private var nextFile: URL?
    private var pendingDeck: AVPlayer?
    private var join: TVJoin?
    private var armed = false
    private var prefetchedLyrics: [LRCLine]?
    private var restoreTempo: (at: Double, speed: Float)?
    func changeAutoMix() {
        autoMix.toggle()
        UserDefaults.standard.set(autoMix, forKey:"music.autoMix")
        cancelJoin()
        if autoMix { prepareJoin() }
    }
    private func cancelJoin() {
        preparation?.cancel()
        preparation = nil
        missedCue = false
        if join != nil { player.currentItem?.audioMix = nil }
        join = nil
        overlap = 0
        armed = false
        player.volume = 1
        pendingDeck?.pause()
        pendingDeck?.replaceCurrentItem(with:nil)
        pendingDeck = nil
        prefetchedLyrics = nil
        if let nextFile { try? FileManager.default.removeItem(at:nextFile); self.nextFile = nil }
    }
    private func prepareJoin() {
        guard autoMix, !missedCue, preparation == nil, let current = state.current, let next = incoming,
              current.id != next.id, let original = player.currentItem else { return }
        preparation = Task { [weak self] in
            var first: URL?, second: URL?
            defer {
                if let first { try? FileManager.default.removeItem(at:first) }
                if let second { try? FileManager.default.removeItem(at:second) }
            }
            do {
                guard let self else { return }
                async let lyrics = Self.loadLyrics(next, duration: next.duration ?? 0)
                second = try await Self.boundedDownload(next.id)
                first = try await Self.boundedDownload(current.id)
                guard let a = first, let b = second,
                      let plan = try await TVJoin.plan(a,b,after:self.state.seconds + 0.7),
                      !Task.isCancelled, self.player.currentItem === original else { return }
                let item = AVPlayerItem(url:b)
                item.audioTimePitchAlgorithm = .spectral
                // AVAudioMix uses each asset's own track ID and local sample clock.
                async let oldTracks = original.asset.loadTracks(withMediaType:.audio)
                async let newTracks = item.asset.loadTracks(withMediaType:.audio)
                guard let from = try await oldTracks.first, let to = try await newTracks.first,
                      !Task.isCancelled, self.player.currentItem === original,
                      let outMix = plan.filter(from, incoming:false),
                      let inMix = plan.filter(to, incoming:true) else { return }
                item.audioMix = inMix
                let ready = AVPlayer(playerItem:item)
                ready.automaticallyWaitsToMinimizeStalling = false
                ready.volume = 0
                self.nextFile = b
                second = nil
                self.pendingDeck = ready
                let cued = await ready.seek(to:CMTime(seconds:plan.cue,preferredTimescale:44100),toleranceBefore:.zero,toleranceAfter:.zero)
                guard cued, !Task.isCancelled, ready === self.pendingDeck else { return }
                guard self.state.seconds < plan.start, plan.end <= self.duration + 0.3 else {
                    self.cancelJoin()
                    self.missedCue = true
                    return
                }
                original.audioMix = outMix
                self.join = plan
                let lines = await lyrics
                if !Task.isCancelled && ready === self.pendingDeck { self.prefetchedLyrics = lines }
            } catch { /* Leave the original player untouched when a recording is unavailable. */ }
        }
    }
    private func tickJoin(_ now: Double) {
        guard playing, player.rate > 0 else { return }
        if let ramp = restoreTempo {
            let t = Float(min(1,max(0,(now-ramp.at)/2)))
            player.rate = ramp.speed + (1-ramp.speed)*t
            if t >= 1 { restoreTempo = nil }
        }
        if preparation == nil { prepareJoin() }
        guard let ready = pendingDeck, let p = join else { return }
        guard ready.status == .readyToPlay else {
            if now >= p.start - 0.1 || ready.status == .failed {
                cancelJoin()
                missedCue = true
            }
            return
        }
        let elapsed = now-p.start
        if !armed {
            guard elapsed >= -0.45 else { return }
            guard elapsed < 0.12, p.end <= duration + 0.3, p.start >= duration*0.7 else {
                cancelJoin()
                missedCue = true
                return
            }
            let host = CMClockGetTime(CMClockGetHostTimeClock())
            ready.setRate(Float(p.rate), time:CMTime(seconds:p.cue+max(0,elapsed)*p.rate,preferredTimescale:44100),
                          atHostTime:CMTimeAdd(host,CMTime(seconds:max(0,-elapsed),preferredTimescale:44100)))
            armed = true
        }
        guard elapsed >= 0 else { return }
        let incomingTime = ready.currentTime().seconds
        if elapsed > 0.32 && (!incomingTime.isFinite || abs(incomingTime-p.cue-elapsed*p.rate) > 0.32) {
            cancelJoin()
            missedCue = true
            return
        }
        let t = min(1,elapsed/(p.end-p.start))
        overlap = t*t*(3-2*t)
        let gain = Float(1 - (p.pivot == true ? 0.18 : 0.095) * pow(sin(.pi*t),2))
        player.volume = gain*Float(cos(.pi*t/2))
        ready.volume = gain*Float(sin(.pi*t/2))
        if t >= 1 { promote() }
    }
    private func promote() {
        guard let ready = pendingDeck, let item = ready.currentItem, let next = incoming, armed else { return }
        let saved = prefetchedLyrics
        let speed = Float(join?.rate ?? 1)
        let pos = ready.currentTime().seconds
        guard pos.isFinite else { cancelJoin();return }
        cues?.cancel()
        recovery?.cancel()
        recovery = nil
        attempted = false
        pendingDeck = nil
        if let observer { player.removeTimeObserver(observer);self.observer = nil }
        player.pause()
        player.replaceCurrentItem(with:nil)
        if let temporary { try? FileManager.default.removeItem(at:temporary) }
        temporary = nextFile
        nextFile = nil
        // The incoming filter now bypasses all samples. Leave the decoder running.
        join = nil
        player = ready
        cancelJoin()
        state.index += 1
        state.seconds = pos
        lyrics = saved ?? []
        started = Date()
        duration = next.duration ?? 0
        restoreTempo = (pos,speed)
        observe(item)
        if saved == nil {
            cues = Task {
                let lines = await Self.loadLyrics(next,duration:duration)
                if !Task.isCancelled { lyrics = lines }
            }
        }
        save()
    }

    private var observer: Any?
    private var cues: Task<Void, Never>?
    private var lastSave = 0.0

    func save() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: "music.v1")
            lastSave = state.seconds
        }
    }

    // Keep the normal AVPlayer stream on healthy routes. Some origins can
    // only deliver a finite byte range, in which case use a temporary file.
    private var recovery: Task<Void, Never>?
    private var temporary: URL?
    private var started = Date()
    private var attempted = false

    func checkPlayback() {
        guard let item = player.currentItem, playing else { return }
        if item.status == .failed || (item.status == .unknown && Date().timeIntervalSince(started) > 7) {
            recover(item)
        }
    }

    func recover(_ source: Any?) {
        guard let item = source as? AVPlayerItem, item === player.currentItem,
              let track = state.current, recovery == nil else { return }
        if attempted {
            failed = true
            playing = false
            return
        }
        cancelJoin()
        attempted = true
        let offset = state.seconds
        recovery = Task {
            do {
                let file = try await Self.boundedDownload(track.id)
                guard !Task.isCancelled, item === player.currentItem else {
                    try? FileManager.default.removeItem(at: file)
                    return
                }
                temporary = file
                recovery = nil
                started = Date()
                attach(AVPlayerItem(url: file), at: offset)
                if playing { player.play() }
            } catch {
                if !Task.isCancelled {
                    recovery = nil
                    failed = true
                    playing = false
                }
            }
        }
    }

    private nonisolated static func boundedDownload(_ id: String) async throws -> URL {
        guard Int64(id) != nil, let url = URL(string: "https://phim.maniakov.bond/api/music/audio?id=apple%3A" + id) else { throw URLError(.badURL) }
        let stride = 524288
        func part(_ offset: Int, _ length: Int?) async throws -> (Data, Int) {
            try Task.checkCancellation()
            var request = URLRequest(url: url, timeoutInterval: 12)
            let end = min(offset + stride, length ?? stride) - 1
            request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                  http.mimeType?.hasPrefix("audio/") == true,
                  let range = http.value(forHTTPHeaderField: "Content-Range"),
                  let total = Int(range.split(separator: "/").last ?? "0"),
                  total > 0, total <= 24 * 1024 * 1024, length == nil || total == length,
                  data.count == min(end + 1, total) - offset,
                  range == "bytes \(offset)-\(offset + data.count - 1)/\(total)" else { throw URLError(.badServerResponse) }
            return (data, total)
        }
        let (first, length) = try await part(0, nil)
        var recording = first
        while recording.count < length {
            try Task.checkCancellation()
            let base = recording.count
            async let one = part(base, length)
            if base + stride < length {
                async let two = part(base + stride, length)
                recording.append(try await one.0)
                recording.append(try await two.0)
            } else { recording.append(try await one.0) }
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try recording.write(to: file, options: .atomic)
        return file
    }

    func stop() {
        cancelJoin()
        restoreTempo = nil
        save()
        player.pause()
        playing = false
        cues?.cancel()
        recovery?.cancel()
        recovery = nil
        attempted = false
        if let temporary { try? FileManager.default.removeItem(at: temporary); self.temporary = nil }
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
        started = Date()
        attach(AVPlayerItem(url: url), at: seconds)
        if play { player.play(); playing = true }
        cues = Task {
            let lines = await Self.loadLyrics(track, duration: self.duration)
            if !Task.isCancelled { self.lyrics = lines }
        }
    }

    private func attach(_ item: AVPlayerItem, at seconds: Double) {
        if let observer { player.removeTimeObserver(observer) }
        player.replaceCurrentItem(with: item)
        if seconds > 0 { player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) }
        observe(item)
    }
    private func observe(_ item: AVPlayerItem) {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 12), queue: .main) { [weak self, weak item] t in
            Task { @MainActor in
                guard let self, let item, self.player.currentItem === item, t.seconds.isFinite else { return }
                if item.duration.seconds.isFinite {
                    let d = item.duration.seconds
                    let expected = self.state.current?.duration ?? 0
                    self.duration = expected > 10 && abs(d/2-expected)<2.5 ? d/2 : d
                }
                self.state.seconds = max(0, t.seconds)
                self.tickJoin(t.seconds)
                if abs(self.lastSave - t.seconds) >= 3 { self.save() }
            }
        }
    }

    private static func loadLyrics(_ song: Song, duration: Double) async -> [LRCLine] {
        var seconds = duration
        if seconds <= 0, let url = URL(string: "https://itunes.apple.com/lookup?country=VN&id=" + song.id),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let tracks = try? AppleCatalog.decode(data) {
            seconds = tracks.first(where: { $0.id == song.id })?.duration ?? 0
        }
        guard !Task.isCancelled, let query = TimedLyricsService.Query(artist: song.artist, title: song.title, duration: seconds) else { return [] }
        return (try? await TimedLyricsService.shared.lookup(query)) ?? []
    }

    func step(_ delta: Int) {
        load(state.queue, state.index + delta)
    }
    func toggle() {
        if failed || player.currentItem == nil { load(state.queue, state.index, at: state.seconds); return }
        if playing { player.pause(); if armed { cancelJoin() }; save() }
        else {
            if duration > 0 && state.seconds >= duration - 0.15 { seek(0) }
            player.play()
        }
        playing.toggle()
    }
    func seek(_ value: Double) {
        cancelJoin()
        player.seek(to: CMTime(seconds: max(0, min(duration, value)), preferredTimescale: 600))
    }
    func finish(_ item: Any?) {
        guard let item = item as? AVPlayerItem, player.currentItem === item else { return }
        if armed && overlap > 0.8 { promote(); return }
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

@MainActor
private struct LyricText: View {
    let row: LRCLine
    let end: Double
    let active: Bool
    let deck: Deck
    private func highlighted(at time: Double) -> Text {
        let words = row.words.isEmpty ? [LRCWord(start: row.start, end: end, text: row.text)] : row.words
        var result = Text("")
        for (i,word) in words.enumerated() {
            let letters = Array(word.text)
            let count = Double(max(1,letters.count))
            let stop = word.end ?? (i + 1 < words.count ? words[i+1].start : end)
            let duration = min(max(stop - word.start, 0.08), max(count * 0.35, 2))
            let held = duration > max(0.85, count * 0.22) && !word.text.trimmingCharacters(in: .whitespaces).contains(" ")
            let vowel = held ? letters.lastIndex {
                let plain = String($0).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                return "aeiouy".contains(plain)
            } : nil
            let unit = vowel == nil ? duration / count : 0.14
            var at = word.start
            for (j,ch) in letters.enumerated() {
                let span = unit + (vowel == j ? duration - count * unit : 0)
                let width = max(0.32, span + 0.09)
                let phase = max(0, min(1, (time - at - span/2)/width + 0.5))
                let pulse = pow(sin(phase * Double.pi), 2)
                let height = vowel == j ? 12.0 : 3.2 + min(2, span * 10)
                result = result + Text(String(ch))
                    .foregroundColor(.white.opacity(phase > 0 ? 1 : 0.52))
                    .baselineOffset(CGFloat(pulse * height))
                at += span
            }
        }
        return result
    }
    var body: some View {
        Group {
            if active {
                TimelineView(.animation(minimumInterval: 1.0/45, paused: !deck.playing)) { _ in
                    highlighted(at: deck.presentationTime)
                }
            } else {
                Text(row.text).foregroundColor(.white.opacity(0.52))
            }
        }
        .font(.system(size: 46, weight: .bold))
        .multilineTextAlignment(.leading)
        .shadow(color: .white.opacity(active ? 0.24 : 0), radius: 11)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct Interlude: View {
    let deck: Deck
    let start: Double
    let end: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/45, paused: !deck.playing)) { _ in
            let duration = max(end - start, 0.1)
            let cycles = max(1, (duration / 2.6).rounded())
            let phase = ((deck.presentationTime - start) * cycles / duration).truncatingRemainder(dividingBy: 1)
            HStack(spacing: 13) {
                ForEach(0..<3, id: \.self) { i in
                    let t = max(0.0, min(1.0, (phase - Double(i) * 0.245) / 0.51))
                    let lift = pow(sin(t * Double.pi), 2)
                    Circle().fill(.white).frame(width: 15, height: 15)
                        .shadow(color: .white.opacity(lift), radius: 12)
                        .opacity(0.4 + lift * 0.6).scaleEffect(1 + 0.38 * lift)
                        .offset(y: -13 * lift)
                }
            }.padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
@MainActor
struct TVMusic: View {
    var onBack: (() -> Void)? = nil
    @FocusState private var topAction: String?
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
                if cinema { fullStage(song) } else { player(song).transition(.opacity) }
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
            if deck.state.current != nil && !deck.hasItem {
                deck.load(deck.state.queue, deck.state.index, at: deck.state.seconds, play: false)
            }
        }
        .onDisappear { deck.stop() }
        .onChange(of: phase) { _, value in if value != .active { deck.save() } }
        .onPlayPauseCommand { deck.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { deck.finish($0.object) }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { event in
            deck.recover(event.object)
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            deck.checkPlayback()
        }
    }

    private var catalog: some View {
        VStack(spacing: 24) {
            HStack(spacing: 30) {
                if let onBack {
                    Button(action: onBack) { Label("Quay lại", systemImage: "chevron.left") }
                        .accessibilityIdentifier("music-back")
                } else {
                    Text("Nhạc").font(.largeTitle.bold())
                }
                TVSearchField(prompt: "Bài hát hoặc nghệ sĩ", text: $query).frame(maxWidth: 540)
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
        .onExitCommand { onBack?() }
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

    @State private var cinema = false
    @State private var hud = true
    @State private var activity = 0
    private func wake() {
        hud = true
        activity += 1
    }
    private func fullStage(_ song: Song) -> some View {
        GeometryReader { g in
            ZStack(alignment:.bottomLeading) {
                Color.black
                AsyncImage(url:song.backdrop) { image in image.resizable().scaledToFill() }
                    placeholder:{ Color(white:0.09) }
                    .frame(width:g.size.width,height:g.size.height).clipped().id(song.id)
                TVLoop(id:song.id,wide:true).frame(width:g.size.width,height:g.size.height)
                if let next = deck.incoming, deck.overlap > 0 {
                    AsyncImage(url:next.backdrop) { image in image.resizable().scaledToFill() }
                        placeholder:{ Color.clear }
                        .frame(width:g.size.width,height:g.size.height).clipped().opacity(deck.overlap)
                }
                LinearGradient(colors:[.black.opacity(0.10),.clear,.black.opacity(0.76)], startPoint:.top,endPoint:.bottom)
                VStack(alignment:.leading,spacing:36) {
                    HStack(spacing:30) {
                        Cover(song:song,size:126)
                        VStack(alignment:.leading,spacing:8) {
                            Text(song.title).font(.title.bold()).lineLimit(1)
                            Text(song.artist).font(.headline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if deck.overlap > 0 { Text("Hòa âm").font(.headline) }
                    }
                    if hud {
                        ProgressView(value:min(deck.duration,deck.state.seconds),total:max(1,deck.duration)).tint(.white)
                        HStack(spacing:36) {
                            controls
                            Spacer()
                            Button { cinema = false } label:{ Image(systemName:"arrow.down.right.and.arrow.up.left") }.accessibilityLabel("Thoát chế độ điện ảnh")
                        }
                    }
                }.padding(.horizontal,104).padding(.bottom,84)
            }.frame(width:g.size.width,height:g.size.height).clipped()
        }.ignoresSafeArea().toolbar(.hidden, for: .tabBar)
        .accessibilityElement(children:.contain).accessibilityIdentifier("cinema-screen")
        // A focus target must survive auto-hide or Menu escapes to the tab bar.
        .focusable(!hud)
        .onMoveCommand { _ in wake() }
        .onTapGesture { wake() }
        .onChange(of:deck.playing) { _,_ in wake() }
        .task(id:activity) {
            do { try await Task.sleep(for:.seconds(3)) } catch { return }
            if deck.playing { withAnimation(.easeOut(duration:0.32)) { hud=false } }
        }
        .onExitCommand { cinema=false }
    }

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
                    ZStack {
                        Cover(song: song,size:465)
                        TVLoop(id:song.id,wide:false).frame(width:465,height:465).clipShape(RoundedRectangle(cornerRadius:26))
                        if deck.overlap > 0, let next = deck.incoming {
                            Cover(song:next,size:465).opacity(deck.overlap)
                        }
                    }.shadow(radius:22).id(song.id)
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
                    if deck.overlap > 0 { Text("Hòa âm").font(.caption).shadow(color:.white,radius:12) }
                    if deck.failed { Text("Chưa phát được bài này").font(.caption) }
                    else if deck.state.seconds > 0.5 {
                        Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel("Đang phát").accessibilityIdentifier("playing-song")
                    }
                }.frame(width: 650)
                if showLyrics && !deck.lyrics.isEmpty {
                    lyricList.frame(width: 820, height: 755)
                }
            }
            VStack {
                HStack(spacing:26) {
                    Button { deck.changeAutoMix() } label: {
                        Label("AutoMix",systemImage:deck.autoMix ? "checkmark.circle.fill" : "circle")
                    }
                    .focused($topAction, equals: "mix")
                    .onMoveCommand { direction in
                        if direction == .right { topAction = "cinema" }
                    }
                    Spacer()
                    Button { wake(); cinema = true } label:{ Image(systemName:"arrow.up.left.and.arrow.down.right") }
                        .accessibilityIdentifier("cinema-mode").accessibilityLabel("Chế độ điện ảnh")
                        .focused($topAction, equals: "cinema")
                        .onMoveCommand { direction in
                            if direction == .left { topAction = "mix" }
                        }
                    Button { deck.expanded = false } label: { Image(systemName: "xmark") }.accessibilityIdentifier("collapse-song")
                }
                Spacer()
            }
        }.onExitCommand { deck.expanded = false }
    }
    private var lyricList: some View {
        let line = LRCParser.activeIndex(in: deck.lyrics, at: deck.state.seconds)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 35) {
                    ForEach(Array(deck.lyrics.enumerated()), id: \.element.id) { index, row in
                        let previousEnd = index == 0 ? 0.0 : (deck.lyrics[index - 1].words.last?.end ?? row.start)
                        let next = index + 1 < deck.lyrics.count ? deck.lyrics[index + 1].start : deck.duration
                        if row.start - previousEnd >= 3.8 && deck.state.seconds >= previousEnd && deck.state.seconds < row.start {
                            Interlude(deck: deck, start: previousEnd, end: row.start)
                        }
                        Button { deck.seek(row.start) } label: {
                            LyricText(row: row, end: next, active: line == row.id, deck: deck)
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
