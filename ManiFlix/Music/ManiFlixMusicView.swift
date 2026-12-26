import SwiftUI
import WebKit
#if os(iOS)
import AVFoundation
#endif

#if os(iOS)
struct ManiFlixMusicView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var expanded = false
    @State private var waiting = AppState.shared.activeEngine != nil
    @ObservedObject private var prefs = AppPreferences.shared

    private var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var fullPlayer: Bool { expanded && phone }

    // Match Music.html behind the status bar and floating tabs. Keep the
    // library controls and the mini-player within the safe area.
    private var musicBackground: Color {
        Color(.sRGB, red: 11.0 / 255, green: 11.0 / 255, blue: 16.0 / 255)
    }

    @ViewBuilder private var player: some View {
        let surface = MusicSurface(onExpansion: { expanded = $0 })
            .ignoresSafeArea(.container, edges: fullPlayer ? .vertical : [])
        if #available(iOS 16.0, *) {
            surface
                .toolbar(fullPlayer ? .hidden : .automatic, for: .tabBar)
                .toolbarBackground(phone ? .hidden : .automatic, for: .tabBar)
        } else {
            surface
        }
    }

    var body: some View {
        Group {
            if waiting { Color.clear } else { player }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        .background(musicBackground.ignoresSafeArea())
        .navigationBarBackButtonHidden(phone)
        .navigationBarHidden(phone)
        .simultaneousGesture(
            DragGesture(minimumDistance: 18, coordinateSpace: .global)
                .onEnded { drag in
                    guard phone, !expanded, !waiting, drag.startLocation.x <= 24,
                          drag.translation.width > 80,
                          drag.translation.width > abs(drag.translation.height) * 2 else { return }
                    dismiss()
                }
        )
        .alert(prefs.tr("Dừng phim để nghe nhạc?", "Stop the movie to play music?"),
               isPresented: $waiting) {
            Button(prefs.tr("Nghe nhạc", "Play music")) { AppState.shared.stopPlaybackCompletely() }
            Button(prefs.tr("Hủy", "Cancel"), role: .cancel) { dismiss() }
        }
    }
}
#endif

@MainActor
final class MusicNavigation: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    #if os(iOS)
    let backgroundPlayer = MusicBackgroundPlayer()
    private weak var musicWeb: WKWebView?
    @objc private func resignMusic() {
        if let web = musicWeb { backgroundPlayer.setActive(false, web: web) }
    }
    @objc private func resumeMusic() {
        if let web = musicWeb { backgroundPlayer.setActive(true, web: web) }
    }
    func detach() {
        NotificationCenter.default.removeObserver(self)
        backgroundPlayer.stop()
        musicWeb = nil
    }
    #endif
    var onExpansion: ((Bool) -> Void)?
    private let stateKey = "mf.music.snapshot.v1"

    func makePlayer() -> WKWebView {
        let config = WKWebViewConfiguration()
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        if #available(iOS 15.4, *) { config.preferences.isElementFullscreenEnabled = true }
        #endif
        config.mediaTypesRequiringUserActionForPlayback = []
        let scripts = config.userContentController
        scripts.add(self, name: "musicSnapshot")
        if let data = UserDefaults.standard.data(forKey: stateKey) {
            let restore = "window.mfSaved=JSON.parse(new TextDecoder().decode(Uint8Array.from(atob('\(data.base64EncodedString())'),c=>c.charCodeAt(0))))"
            scripts.addUserScript(WKUserScript(source: restore, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        #if os(iOS)
        scripts.add(self, name: "musicExpansion")
        scripts.add(self, name: "musicPlayback")
        scripts.add(self, name: "nativeMusic")
        let english = AppPreferences.shared.tr("vi", "en") == "en"
        scripts.addUserScript(WKUserScript(source: "window.mfEnglish=\(english)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        #if os(iOS)
        musicWeb = web
        NotificationCenter.default.addObserver(self, selector: #selector(resignMusic), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumeMusic), name: UIApplication.didBecomeActiveNotification, object: nil)
        web.isOpaque = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        #endif
        if let file = Bundle.main.url(forResource: "Music", withExtension: "html"),
           let html = try? String(contentsOf: file, encoding: .utf8) {
            web.loadHTMLString(html, baseURL: URL(string: "https://phim.maniakov.bond/Music"))
        }
        return web
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        #if os(iOS)
        if message.frameInfo.isMainFrame, message.name == "nativeMusic",
           let web = message.webView, let raw = message.body as? String {
            backgroundPlayer.receive(raw, web: web)
            return
        }
        // Activate only when the music surface starts playback, never on navigation.
        if message.frameInfo.isMainFrame, message.name == "musicPlayback" {
            let session = AVAudioSession.sharedInstance()
            do {
                if session.category != .playback || session.mode != .default {
                    try session.setCategory(.playback, mode: .default)
                }
                try session.setActive(true)
            } catch {
                #if DEBUG
                print("Music audio session unavailable", error.localizedDescription)
                #endif
            }
            return
        }
        #endif
        if message.frameInfo.isMainFrame, message.name == "musicExpansion" {
            if let value = message.body as? Bool { onExpansion?(value) }
            return
        }
        guard message.frameInfo.isMainFrame, message.name == "musicSnapshot",
              let raw = message.body as? String, raw.utf8.count < 2_000_000,
              let data = raw.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { return }
        UserDefaults.standard.set(data, forKey: stateKey)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
        } else if action.navigationType == .other &&
                    (url?.absoluteString == "about:blank" || (url?.host == "phim.maniakov.bond" && url?.path == "/Music")) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let file = Bundle.main.url(forResource: "Music", withExtension: "html"),
           let html = try? String(contentsOf: file, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: URL(string: "https://phim.maniakov.bond/Music"))
        }
    }
}

#if os(iOS)
struct MusicSurface: UIViewRepresentable {
    @Environment(\.scenePhase) private var phase
    var onExpansion: ((Bool) -> Void)? = nil
    func makeCoordinator() -> MusicNavigation {
        let coordinator = MusicNavigation()
        coordinator.onExpansion = onExpansion
        return coordinator
    }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.makePlayer() }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.backgroundPlayer.setActive(phase == .active, web: view)
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: MusicNavigation) {
        coordinator.detach()
        view.evaluateJavaScript("window.mfSuspend?.()")
        view.pauseAllMediaPlayback(completionHandler: nil)
    }
}
#else
struct MusicSurface: NSViewRepresentable {
    func makeCoordinator() -> MusicNavigation { MusicNavigation() }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.makePlayer() }
    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: MusicNavigation) {
        view.evaluateJavaScript("window.mfSuspend?.()")
        view.pauseAllMediaPlayback(completionHandler: nil)
    }
}
#endif

#if os(iOS)
import AVFoundation
import MediaPlayer
import WebKit
import UIKit

/// WKWebView's audio clock can be suspended with its page. While the scene is
/// inactive exactly one AVPlayer owns playback and the system transport controls.
@MainActor
final class MusicBackgroundPlayer: NSObject {
    struct Track: Decodable {
        let id, title, artist: String
        let albumName, cover: String?
        let duration: Double?
        var url: URL? {
            guard id.range(of: #"^apple:[0-9]{1,16}$"#, options: .regularExpression) != nil else { return nil }
            return URL(string: "https://phim.maniakov.bond/api/music/audio?id=apple%3A" + String(id.dropFirst(6)))
        }
    }
    struct Transfer: Decodable {
        let queue: [Track]
        let index: Int
        let seconds: Double
        let volume: Float
        let repeating: Bool
        let motion: String?
    }

    private let player = AVPlayer()
    private var transfer: Transfer?
    private var index = 0
    private var startAt: Double = 0
    private var wantsPlay = false
    private var controls: [(MPRemoteCommand, Any)] = []
    private var metadata = [String: Any]()
    private var imageTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var active = true
    private var ended = false
    private var artworkFile: URL?
    private var currentID: String? {
        guard let t = transfer else { return nil }
        return t.queue[index].id
    }

    func setActive(_ value: Bool, web: WKWebView) {
        guard value != active else { return }
        active = value
        if value {
            restore(web)
        } else {
            web.evaluateJavaScript("window.mfTakePlayback?.()")
        }
    }

    func receive(_ raw: String, web: WKWebView) {
        guard transfer == nil else { return }
        guard !active, raw.utf8.count < 250000,
              let t = try? JSONDecoder().decode(Transfer.self, from: Data(raw.utf8)),
              t.queue.indices.contains(t.index), t.queue[t.index].url != nil else {
            web.evaluateJavaScript("window.mfReturnPlayback?.(null)")
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            web.evaluateJavaScript("window.mfReturnPlayback?.(null)")
            return
        }
        transfer = t
        index = t.index
        player.volume = min(1, max(0, t.volume))
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        installCommands()
        play(at: t.seconds)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    private func play(at seconds: Double) {
        guard let t = transfer, let url = t.queue[index].url else { return }
        let track = t.queue[index]
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 8
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(self, selector: #selector(finished(_:)), name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        NotificationCenter.default.addObserver(self, selector: #selector(failed(_:)), name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
        player.replaceCurrentItem(with: item)
        ended = false
        wantsPlay = true
        startAt = max(0, seconds)
        if startAt > 0 { seek(startAt) }
        player.play()
        metadata = [MPMediaItemPropertyTitle: track.title, MPMediaItemPropertyArtist: track.artist,
                    MPMediaItemPropertyAlbumTitle: track.albumName ?? ""]
        update()
        loadCover(track, item: item, motion: index == t.index ? t.motion : nil)
    }

    private func seek(_ seconds: Double) {
        startAt = max(0, seconds)
        let target = CMTime(seconds: startAt, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func position() -> Double {
        let seconds = player.currentTime().seconds
        return seconds.isFinite && seconds > 0 ? seconds : startAt
    }

    private func update() {
        guard let t = transfer, let item = player.currentItem else { return }
        if item.status == .failed { wantsPlay = false }
        let duration = t.queue[index].duration ?? 0
        if duration > 0 { metadata[MPMediaItemPropertyPlaybackDuration] = duration }
        metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position()
        metadata[MPNowPlayingInfoPropertyPlaybackRate] = player.rate
        MPNowPlayingInfoCenter.default().nowPlayingInfo = metadata
    }

    @objc private func finished(_ note: Notification) {
        guard let t = transfer, let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
        if t.repeating { seek(0); player.play() }
        else if t.queue.indices.contains(index+1) { move(1) }
        else { ended = true; wantsPlay = false; update() }
    }

    @objc private func failed(_ note: Notification) {
        wantsPlay = false
        update()
    }

    private func move(_ step: Int) {
        guard let t = transfer, t.queue.indices.contains(index+step), t.queue[index+step].url != nil else { return }
        index += step
        play(at: 0)
    }

    private func installCommands() {
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (MusicBackgroundPlayer) -> Void) {
            let token = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.transfer != nil else { return }
                    action(self)
                    self.update()
                }
                return .success
            }
            controls.append((command, token))
        }
        bind(center.playCommand) { $0.resume() }
        bind(center.pauseCommand) { $0.pause() }
        bind(center.togglePlayPauseCommand) { p in
            if p.player.timeControlStatus == .paused { p.resume() } else { p.pause() }
        }
        bind(center.nextTrackCommand) { $0.move(1) }
        bind(center.previousTrackCommand) { p in
            if p.position() > 3 || p.index == 0 { p.seek(0) } else { p.move(-1) }
        }
        let seekCommand = center.changePlaybackPositionCommand
        let token = seekCommand.addTarget { [weak self] e in
            guard let seconds = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(seconds); self?.update() }
            return .success
        }
        controls.append((seekCommand, token))
    }

    private func resume() {
        if ended { seek(0); ended = false }
        wantsPlay = true
        player.play()
    }
    private func pause() {
        wantsPlay = false
        player.pause()
    }

    private func restore(_ web: WKWebView) {
        guard let id = currentID else { return }
        let failed = player.currentItem?.status == .failed
        let shouldPlay = wantsPlay && (failed || player.timeControlStatus != .paused)
        let state: [String: Any] = ["id": id, "seconds": ended ? 0 : position(), "play": shouldPlay]
        stop()
        web.callAsyncJavaScript("window.mfReturnPlayback?.(state)", arguments: ["state": state], in: nil, in: .page) { _ in }
    }

    func stop() {
        guard transfer != nil else { return }
        transfer = nil
        player.pause()
        if let token = timeObserver { player.removeTimeObserver(token); timeObserver = nil }
        NotificationCenter.default.removeObserver(self)
        player.replaceCurrentItem(with: nil)
        imageTask?.cancel()
        imageTask = nil
        for (command, target) in controls { command.removeTarget(target) }
        controls.removeAll()
        metadata.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        clearVideo()
    }

    private func clearVideo() {
        if let file = artworkFile { try? FileManager.default.removeItem(at: file) }
        artworkFile = nil
    }

    private func loadCover(_ track: Track, item: AVPlayerItem, motion: String?) {
        imageTask?.cancel()
        clearVideo()
        let cover = (track.cover ?? "").replacingOccurrences(of: #"/\d+x\d+bb\."#, with: "/800x800bb.", options: .regularExpression)
        guard let url = URL(string: cover), url.scheme == "https", url.host?.hasSuffix(".mzstatic.com") == true else { return }
        imageTask = Task { [weak self, weak item] in
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled, let self, let item, item === self.player.currentItem,
                      response.mimeType?.hasPrefix("image/") == true, data.count <= 6_000_000,
                      let image = UIImage(data: data) else { return }
                self.metadata[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.update()
                #if compiler(>=6.2)
                if #available(iOS 26.0, *),
                   MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(MPNowPlayingInfoProperty1x1AnimatedArtwork),
                   !ProcessInfo.processInfo.isLowPowerModeEnabled, !UIAccessibility.isReduceMotionEnabled,
                   let motion, let video = URL(string: motion), video.scheme == "https",
                   video.host == "mvod.itunes.apple.com", video.path.hasPrefix("/itunes-assets/HLSVideo"),
                   video.pathExtension.lowercased() == "mp4" {
                    var request = URLRequest(url: video)
                    request.allowsConstrainedNetworkAccess = false
                    request.timeoutInterval = 12
                    let (temp, result) = try await URLSession.shared.download(for: request)
                    guard !Task.isCancelled, self.player.currentItem === item,
                          (result as? HTTPURLResponse)?.statusCode == 200,
                          result.url?.host == video.host, result.expectedContentLength <= 16_000_000 else { return }
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                    try FileManager.default.moveItem(at: temp, to: file)
                    self.artworkFile = file
                    let movie = AVURLAsset(url: file)
                    guard let visual = try await movie.loadTracks(withMediaType: .video).first else { return }
                    let size = try await visual.load(.naturalSize)
                    guard !Task.isCancelled, self.player.currentItem === item, size.width > 0, size.width == size.height else { return }
                    let animated = MPMediaItemAnimatedArtwork(artworkID: motion,
                        previewImageRequestHandler: { _, reply in reply(image) },
                        videoAssetFileURLRequestHandler: { _, reply in reply(file) })
                    self.metadata[MPNowPlayingInfoProperty1x1AnimatedArtwork] = animated
                    self.update()
                }
                #endif
            } catch { /* A failed cover must not interrupt the audio. */ }
        }
    }
}
#endif
