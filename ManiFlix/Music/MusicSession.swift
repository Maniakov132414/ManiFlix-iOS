import AVFoundation
import Combine
import WebKit
import SwiftUI

@MainActor
final class MusicSession: NSObject, ObservableObject, WKNavigationDelegate {
    @Published private(set) var queue: [AppleTrack] = []
    @Published private(set) var favorites: [AppleTrack] = []
    @Published private(set) var current: AppleTrack?
    enum Mode: String { case song, mv }
    @Published private(set) var mode = Mode.song
    enum AudioState { case empty, loading, ready, failed }
    @Published private(set) var audioState = AudioState.empty
    @Published private(set) var resolving = false
    @Published private(set) var switching = false
    @Published private(set) var videoID: String?
    @Published private(set) var songID: String?
    @Published private(set) var player: WKWebView?
    private var request: Task<Void, Never>?
    private var navigation: WKNavigation?
    private let audio = AVPlayer()
    private var audioStatus: AnyCancellable?
    private var audioEnded: AnyCancellable?
    private var audioRetry: Task<Void, Never>?
    private var audioFailure: AnyCancellable?
    private var localFile: URL?
    private var scopedFile: URL?
    private var remoteAudio: URL?
    private var seconds: TimeInterval = 0
    private var resume = true

    private var index: Int? { queue.firstIndex { $0.id == current?.id } }
    var canGoBack: Bool { (index ?? 0) > 0 }
    var canAdvance: Bool { index.map { $0 + 1 < queue.count } ?? false }

    func favorite(_ track: AppleTrack) {
        if let i = favorites.firstIndex(where: { $0.id == track.id }) {
            favorites.remove(at: i)
        } else {
            favorites.insert(track, at: 0)
        }
    }

    func enqueue(_ track: AppleTrack) {
        guard !queue.contains(where: { $0.id == track.id }) else { return }
        queue.append(track)
    }

    func remove(_ track: AppleTrack) {
        guard current?.id != track.id else { return }
        queue.removeAll { $0.id == track.id }
    }

    func select(_ track: AppleTrack, from tracks: [AppleTrack]) {
        if !queue.contains(where: { $0.id == track.id }) { queue = tracks }
        start(track)
    }

    func step(_ delta: Int) {
        guard let i = index, queue.indices.contains(i + delta) else { return }
        start(queue[i + delta])
    }

    private func start(_ track: AppleTrack) {
        clearPlayback()
        current = track
        mode = .song
        seconds = 0
        resume = true
        lookup(track)
    }

    private func lookup(_ track: AppleTrack) {
        request?.cancel()
        resolving = false
        let selected = mode
        if selected == .song, let url = localFile ?? remoteAudio {
            loadAudio(url)
            return
        }
        if selected == .mv, let id = videoID {
            loadMV(id)
            return
        }
        // The media server resolves the recording. MV discovery can finish later.
        if selected == .song, let id = Int64(track.id), id > 0, String(id) == track.id,
           let url = URL(string: "https://phim.maniakov.bond/api/music/audio?id=apple%3A\(id)") {
            remoteAudio = url
            loadAudio(url)
        }
        resolving = selected == .mv || remoteAudio == nil
        request = Task { [weak self] in
            let result = await MusicVideoIDs.lookup(track, mv: selected == .mv, token: AppState.shared.token)
            guard let self, !Task.isCancelled, self.current?.id == track.id, self.mode == selected else { return }
            self.resolving = false
            if let song = result?.songId { self.songID = song }
            if let video = result?.videoId, self.videoID == nil { self.videoID = video }
            if let url = result?.audioSource(for: track.lyricsID) { self.remoteAudio = url }
            if selected == .song, self.audioState == .empty, let url = self.remoteAudio { self.loadAudio(url) }
            if selected == .mv, let id = self.videoID { self.loadMV(id) }
        }
    }

    func choose(_ next: Mode) {
        guard current != nil, mode != next, !switching else { return }
        request?.cancel()
        if mode == .song { saveAudioClock() }
        if let player {
            leaveMV(player) { [weak self] in self?.activate(next) }
        } else {
            activate(next)
        }
    }

    private func activate(_ next: Mode) {
        guard let current else { return }
        mode = next
        lookup(current)
    }

    func pasteMV(_ input: String) -> Bool {
        guard mode == .mv, !switching, let id = MusicVideoIDs.fromLink(input) else { return false }
        request?.cancel()
        resolving = false
        if let player {
            leaveMV(player) { [weak self] in self?.loadMV(id) }
        } else {
            loadMV(id)
        }
        return true
    }

    func useFile(_ url: URL, trackID: String) {
        guard current?.id == trackID, mode == .song, url.isFileURL else { return }
        request?.cancel()
        resolving = false
        saveAudioClock()
        releaseFile()
        if url.startAccessingSecurityScopedResource() { scopedFile = url }
        localFile = url
        loadAudio(url)
    }

    private func releaseFile() {
        scopedFile?.stopAccessingSecurityScopedResource()
        scopedFile = nil
        localFile = nil
    }

    var isPlaying: Bool { audio.timeControlStatus != .paused }
    var duration: Double {
        let value = audio.currentItem?.duration.seconds ?? 0
        if localFile == nil, let expected = current?.duration, expected > 10, value.isFinite,
           abs(value / 2 - expected) <= min(2.5, expected * 0.015) { return value / 2 }
        return value.isFinite && value > 0 ? value : current?.duration ?? 0
    }

    func songTime() -> TimeInterval? {
        guard mode == .song, audioState == .ready else { return nil }
        let value = audio.currentTime().seconds
        return value.isFinite && value >= 0 ? value : nil
    }

    private func saveAudioClock() {
        if let time = songTime() {
            seconds = time
            resume = isPlaying
        }
        stopAudio()
    }

    private func stopAudio() {
        audioRetry?.cancel()
        audioRetry = nil
        audioEnded = nil
        audioStatus = nil
        audioFailure = nil
        audio.pause()
        audio.replaceCurrentItem(with: nil)
        audioState = .empty
    }

    private func loadAudio(_ url: URL, attempt: Int = 0) {
        stopAudio()
        audioState = .loading
        let item = AVPlayerItem(url: url)
        audio.replaceCurrentItem(with: item)
        audioEnded = NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                guard let self, let item, self.audio.currentItem === item, self.canAdvance else { return }
                self.step(1)
            }
        audioFailure = NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                guard let self, let item, self.audio.currentItem === item else { return }
                self.audioState = .failed
            }
        audioStatus = item.publisher(for: \.status, options: [.initial, .new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                guard let self, let item, self.audio.currentItem === item else { return }
                if status == .failed {
                    guard attempt < 2, !url.isFileURL else { self.audioState = .failed; return }
                    guard self.audioRetry == nil else { return }
                    if let time = self.songTime() { self.seconds = time }
                    self.audioRetry = Task { @MainActor [weak self, weak item] in
                        try? await Task.sleep(nanoseconds: attempt == 0 ? 1_100_000_000 : 3_200_000_000)
                        guard !Task.isCancelled, let self, let item, self.audio.currentItem === item else { return }
                        self.audioRetry = nil
                        self.loadAudio(url, attempt: attempt + 1)
                    }
                }
                guard status == .readyToPlay, self.audioState == .loading else { return }
                self.seekThenResume(item)
            }
    }

    private func seekThenResume(_ item: AVPlayerItem) {
        if duration > 0, seconds >= duration {
            seconds = duration
            resume = false
        }
        if seconds == 0 {
            audioState = .ready
            if resume { playAudio() }
            return
        }
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        audio.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak item] finished in
            Task { @MainActor in
                guard let self, let item, self.audio.currentItem === item, self.audioState == .loading else { return }
                self.audioState = finished ? .ready : .failed
                if finished && self.resume { self.playAudio() }
            }
        }
    }

    private func playAudio() {
        guard mode == .song, audioState == .ready, UIApplication.shared.applicationState == .active else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        resume = true
        audio.play()
    }

    func togglePlayback() {
        guard let time = songTime() else { return }
        if isPlaying {
            pause()
        } else {
            if duration > 0 && time >= duration - 0.05 { seekSong(0) }
            playAudio()
        }
    }

    func seekSong(_ time: TimeInterval) {
        guard audioState == .ready, mode == .song, time.isFinite, time >= 0 else { return }
        seconds = duration > 0 ? min(time, duration) : time
        audio.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                   toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // WKWebView exists exclusively while the visible MV tab is selected.
    private func loadMV(_ id: String) {
        guard mode == .mv, let id = MusicVideoIDs.validated(id) else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        videoID = id
        player = web
        let appID = Bundle.main.bundleIdentifier?.lowercased() ?? "bond.maniakov.maniflix"
        navigation = web.loadHTMLString(Self.document, baseURL: URL(string: "https://\(appID)/"))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard mode == .mv, player === webView, let navigation, navigation === self.navigation,
              let id = MusicVideoIDs.validated(videoID) else { return }
        let play = resume && UIApplication.shared.applicationState == .active
        webView.evaluateJavaScript("window.startMV('\(id)',\(seconds),\(play))", completionHandler: nil)
    }

    private func leaveMV(_ web: WKWebView, then next: @escaping @MainActor () -> Void) {
        switching = true
        request = Task { [weak self] in
            let clock = try? await web.evaluateJavaScript("window.captureMV?.()")
            guard let self, !Task.isCancelled, self.player === web else { return }
            if let values = clock as? [NSNumber], values.count == 2,
               values[0].doubleValue.isFinite, values[0].doubleValue >= 0 {
                self.seconds = values[0].doubleValue
                self.resume = values[1].boolValue && UIApplication.shared.applicationState == .active
            }
            self.stopMV()
            next()
        }
    }

    private func stopMV() {
        navigation = nil
        player?.navigationDelegate = nil
        player?.pauseAllMediaPlayback(completionHandler: nil)
        player?.stopLoading()
        player?.loadHTMLString("", baseURL: nil)
        player = nil
        switching = false
    }

    func pause() {
        resume = false
        audio.pause()
        player?.evaluateJavaScript("window.pauseMusic?.()", completionHandler: nil)
        player?.pauseAllMediaPlayback(completionHandler: nil)
    }

    func open(_ url: URL) {
        pause()
        UIApplication.shared.open(url)
    }

    private func clearPlayback() {
        request?.cancel()
        request = nil
        stopAudio()
        releaseFile()
        stopMV()
        resolving = false
        songID = nil
        videoID = nil
        remoteAudio = nil
    }

    func close() {
        clearPlayback()
        current = nil
    }

    private static let document = """
    <!doctype html><html><head>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <meta name="referrer" content="strict-origin-when-cross-origin">
    <style>html,body,#player{width:100%;height:100%;margin:0;border:0;background:#000}</style>
    </head><body><div id="player"></div><script>
    let player, selected, ready = false, position = 0, resume = false;
    function startMV(id, time, play) {
      selected = id;
      position = time;
      resume = play;
      mount();
    }
    function mount() {
      if (!selected || !window.YT || !YT.Player || player) return;
      player = new YT.Player('player', {
        width: '100%', height: '100%',
        playerVars: {playsinline: 1, controls: 1, origin: new URL(document.baseURI).origin},
        events: {
          onReady: e => {
            ready = true;
            const source = {videoId: selected, startSeconds: position};
            if (resume && !document.hidden) e.target.loadVideoById(source);
            else e.target.cueVideoById(source);
          },
          onStateChange: e => {
            if (document.hidden && e.data === YT.PlayerState.PLAYING) pauseMusic();
          }
        }
      });
    }
    function onYouTubeIframeAPIReady() { mount(); }
    function pauseMusic() {
      resume = false;
      if (ready) player.pauseVideo();
    }
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) pauseMusic();
    });
    function captureMV() {
      if (!ready) return [];
      const state = player.getPlayerState();
      const time = player.getCurrentTime();
      if (state === YT.PlayerState.ENDED) {
        position = 0;
        resume = false;
      } else if (state === YT.PlayerState.PLAYING || state === YT.PlayerState.PAUSED ||
                 (state === YT.PlayerState.BUFFERING && time > 0)) {
        if (Number.isFinite(time) && time >= 0) position = time;
        resume = state !== YT.PlayerState.PAUSED;
      }
      player.pauseVideo();
      return [position, resume ? 1 : 0];
    }
    </script><script src="https://www.youtube.com/iframe_api" async></script></body></html>
    """
}

struct MusicYouTubePlayer: UIViewRepresentable {
    let player: WKWebView
    func makeUIView(context: Context) -> WKWebView { player }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
