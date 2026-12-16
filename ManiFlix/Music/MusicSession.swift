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
    @Published private(set) var requestedMode = Mode.song
    @Published private(set) var resolving = false
    @Published private(set) var videoID: String?
    private var sources: [String: [Mode: String]] = [:]
    private var pageReady = false
    private var navigation: WKNavigation?

    private(set) lazy var player: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        return web
    }()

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
        pause()
        pageReady = false
        mode = .song
        requestedMode = .song
        current = track
        videoID = sources[track.id]?[mode]
        resolving = videoID == nil
        navigation = player.loadHTMLString(Self.document, baseURL: URL(string: "https://phim.maniakov.bond/"))
    }

    func resolve(_ track: AppleTrack) async {
        let selected = requestedMode
        guard current?.id == track.id, sources[track.id]?[selected] == nil else { return }
        resolving = true
        let ids = await MusicVideoIDs.lookup(track, mv: selected == .mv, token: AppState.shared.token)
        guard current?.id == track.id, selected == requestedMode, !Task.isCancelled else { return }
        if let song = ids?.songId, sources[track.id]?[.song] == nil {
            sources[track.id, default: [:]][.song] = song
        }
        if let mv = ids?.videoId, sources[track.id]?[.mv] == nil {
            sources[track.id, default: [:]][.mv] = mv
        }
        resolving = false
        if sources[track.id]?[selected] != nil { choose(selected) }
    }

    func paste(_ input: String) -> Bool {
        guard let track = current, let id = MusicVideoIDs.fromLink(input) else { return false }
        sources[track.id, default: [:]][requestedMode] = id
        choose(requestedMode)
        return true
    }

    func choose(_ next: Mode) {
        guard let track = current else { return }
        if requestedMode == next && sources[track.id]?[next] == nil { return }
        requestedMode = next
        guard let id = sources[track.id]?[next] else {
            // Keep the current visible player and clock intact during the lookup.
            if videoID == nil { mode = next }
            resolving = true
            return
        }
        resolving = false
        mode = next
        videoID = id
        updateSource()
    }

    private func updateSource() {
        guard pageReady, let id = MusicVideoIDs.validated(videoID) else { return }
        player.evaluateJavaScript("window.selectSource('\(id)')", completionHandler: nil)
    }

    func songTime() async -> TimeInterval? {
        guard pageReady, mode == .song, videoID != nil,
              let value = try? await player.evaluateJavaScript("window.songClock()"),
              let components = value as? [NSNumber], components.count == 2 else { return nil }
        let time = components[0].doubleValue
        let duration = components[1].doubleValue
        guard time.isFinite, duration.isFinite, duration > 0, time >= 0 else { return nil }
        return min(time, duration)
    }

    func seekSong(_ time: TimeInterval) {
        guard pageReady, mode == .song, videoID != nil, time.isFinite, time >= 0 else { return }
        player.evaluateJavaScript("window.seekSong(\(time))", completionHandler: nil)
    }

    func pause() {
        guard current != nil else { return }
        player.evaluateJavaScript("window.pauseMusic?.()", completionHandler: nil)
        player.pauseAllMediaPlayback(completionHandler: nil)
    }

    func open(_ url: URL) {
        pause()
        UIApplication.shared.open(url)
    }

    func close() {
        guard current != nil else { return }
        pause()
        pageReady = false
        player.stopLoading()
        player.loadHTMLString("", baseURL: nil)
        current = nil
        videoID = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard current != nil, let navigation, navigation === self.navigation else { return }
        pageReady = true
        updateSource()
    }

    // A single visible iframe survives changes between song and MV.
    private static let document = """
    <!doctype html><html><head>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <meta name="referrer" content="strict-origin-when-cross-origin">
    <style>html,body,#player{width:100%;height:100%;margin:0;border:0;background:#000}</style>
    </head><body><div id="player"></div><script>
    let player, selected = null, ready = false, position = 0, resume = false;
    function applySource() {
      if (!selected || !ready) return;
      const source = {videoId: selected, startSeconds: position};
      if (resume) player.loadVideoById(source);
      else player.cueVideoById(source);
    }
    function mount() {
      if (!selected || !window.YT || !YT.Player || player) return;
      player = new YT.Player('player', {
        width: '100%', height: '100%',
        playerVars: {playsinline: 1, controls: 1, origin: 'https://phim.maniakov.bond'},
        events: {onReady: e => {
          if (e.target !== player) return;
          ready = true;
          applySource();
        }}
      });
    }
    function onYouTubeIframeAPIReady() { mount(); }
    function pauseMusic() {
      resume = false;
      if (ready) player.pauseVideo();
    }
    function songClock() {
      if (!ready || !selected) return [];
      const time = player.getPlayerState() === YT.PlayerState.CUED ? position : player.getCurrentTime();
      return [time, player.getDuration()];
    }
    function seekSong(time) {
      if (!ready || !selected) return;
      position = Math.min(time, player.getDuration() || time);
      player.seekTo(position, true);
    }
    function selectSource(id) {
      if (!id || id === selected) return;
      if (ready && selected) {
        const state = player.getPlayerState();
        if (state !== YT.PlayerState.CUED && state !== -1) {
          position = state === YT.PlayerState.ENDED ? 0 : (player.getCurrentTime() || 0);
          resume = state === YT.PlayerState.PLAYING || state === YT.PlayerState.BUFFERING;
        }
      }
      selected = id;
      if (ready) applySource();
      else mount();
    }
    </script><script src="https://www.youtube.com/iframe_api" async></script></body></html>
    """
}

struct MusicYouTubePlayer: UIViewRepresentable {
    let player: WKWebView
    func makeUIView(context: Context) -> WKWebView { player }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
