import Combine
import WebKit
import SwiftUI

@MainActor
final class MusicSession: NSObject, ObservableObject, WKNavigationDelegate {
    @Published private(set) var queue: [AppleTrack] = []
    @Published private(set) var favorites: [AppleTrack] = []
    @Published private(set) var current: AppleTrack?
    @Published private(set) var unavailable = false

    private(set) lazy var player: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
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
        if current != nil { pause() }
        current = track
        unavailable = false
        player.load(URLRequest(url: track.embeddedPlayer))
    }

    func pause() {
        if current != nil { player.pauseAllMediaPlayback(completionHandler: nil) }
    }

    func open(_ url: URL) {
        guard current != nil else { UIApplication.shared.open(url); return }
        player.pauseAllMediaPlayback { UIApplication.shared.open(url) }
    }

    func close() {
        guard current != nil else { return }
        pause()
        player.stopLoading()
        player.loadHTMLString("", baseURL: nil)
        current = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { unavailable = true }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { unavailable = true }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated || action.targetFrame == nil {
            decisionHandler(.cancel)
            if let url = action.request.url, url.scheme == "https", url.host == "music.apple.com" {
                open(url)
            }
            return
        }
        decisionHandler(.allow)
    }
}

struct AppleMusicPlayer: UIViewRepresentable {
    let player: WKWebView
    func makeUIView(context: Context) -> WKWebView { player }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
