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
        let english = AppPreferences.shared.tr("vi", "en") == "en"
        scripts.addUserScript(WKUserScript(source: "window.mfEnglish=\(english)", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        #if os(iOS)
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
        if phase != .active { view.evaluateJavaScript("window.mfCheckpoint?.()") }
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: MusicNavigation) {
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
