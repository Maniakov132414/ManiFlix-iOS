import SwiftUI
import AVKit

struct TVLoop: UIViewRepresentable {
    let id: String
    let wide: Bool
    var onPortrait: ((CGFloat) -> Void)? = nil
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
        var task: Task<Void,Never>?
        var looper: AVPlayerLooper?
        var queue: AVQueuePlayer?
        var identity = ""
        func clear() {
            task?.cancel()
            queue?.pause()
            looper?.disableLooping()
            video.player = nil
            looper = nil
            queue = nil
            identity = ""
        }
        func show(_ id: String, wide: Bool, onPortrait: ((CGFloat) -> Void)?) {
            guard identity != id, Int64(id) != nil else { return }
            clear()
            identity = id
            task = Task { [weak self] in
                let root = "https://phim.maniakov.bond/api/music/"
                guard let url = URL(string: root + "motion?id=apple%3A" + id),
                      let (data, _) = try? await URLSession.shared.data(from: url),
                      let meta = try? JSONSerialization.jsonObject(with: data) as? [String:Any] else { return }
                var urls: [URL] = []
                if meta["trackClip"] as? String == "apple:" + id,
                   let file = URL(string: root + "track-art?id=apple%3A" + id) { urls.append(file) }
                if let src = meta["mp4"] as? String, src.hasPrefix("https://mvod.itunes.apple.com/itunes-assets/HLSVideo"),
                   let file = URL(string: src) { urls.append(file) }
                for file in urls {
                    if Task.isCancelled { return }
                    let asset = AVURLAsset(url: file)
                    guard let d = try? await asset.load(.duration), d.seconds > 0, d.seconds <= 90,
                          let track = try? await asset.loadTracks(withMediaType: .video).first,
                          let size = try? await track.load(.naturalSize), let self,
                          !Task.isCancelled, self.identity == id else { continue }
                    let portrait = file.host == "phim.maniakov.bond"
                    if portrait && (size.width <= 0 || size.width >= size.height || d.seconds > 30) { continue }
                    let queue = AVQueuePlayer()
                    queue.isMuted = true
                    queue.allowsExternalPlayback = false
                    self.video.videoGravity = portrait ? .resizeAspect : .resizeAspectFill
                    if portrait { onPortrait?(size.width / size.height) }
                    self.queue = queue
                    self.looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(asset: asset))
                    self.video.player = queue
                    queue.play()
                    return
                }
            }
        }
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ uiView: Surface, context: Context) { uiView.show(id,wide:wide,onPortrait:onPortrait) }
    static func dismantleUIView(_ uiView: Surface, coordinator: ()) { uiView.clear() }
}
