import SwiftUI
import AVKit
import JavaScriptCore

// Use the same offline analysis and transition picker as the browser, without
// a WebView or network access from the JavaScript context.
struct TVJoin: Decodable {
    let start, end, cue, rate: Double
    let beats: Int?
    static func plan(_ a: URL, _ b: URL, after: Double) async throws -> TVJoin? {
        let first = try await samples(a)
        let second = try await samples(b)
        try Task.checkCancellation()
        guard let file = Bundle.main.url(forResource: "MixAnalysis", withExtension: "txt"),
              let js = JSContext() else { return nil }
        js.evaluateScript(try String(contentsOf: file, encoding: .utf8))
        for (key, data) in [("a",first),("b",second)] {
            try Task.checkCancellation()
            guard let array = js.evaluateScript("new Float32Array(\(data.count / 4))"),
                  let dest = JSObjectGetTypedArrayBytesPtr(js.jsGlobalContextRef, array.jsValueRef, nil) else { return nil }
            data.copyBytes(to: dest.assumingMemoryBound(to: UInt8.self), count: data.count)
            js.setObject(array, forKeyedSubscript: "pcm" as NSString)
            js.evaluateScript("var \(key)=analyseTrack(pcm,11025);pcm=null")
            guard js.exception == nil else { return nil }
        }
        guard let json = js.evaluateScript("JSON.stringify(chooseTransition(a,b,\(after))||tailTransition(a,b,\(after)))")?.toString() else { return nil }
        return try JSONDecoder().decode(TVJoin?.self, from: Data(json.utf8))
    }

    private static func samples(_ file: URL) async throws -> Data {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw URLError(.cannotDecodeContentData) }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey:kAudioFormatLinearPCM, AVNumberOfChannelsKey:1, AVSampleRateKey:11025,
            AVLinearPCMIsFloatKey:true, AVLinearPCMBitDepthKey:32, AVLinearPCMIsNonInterleaved:false
        ])
        guard reader.canAdd(output) else { throw URLError(.cannotDecodeContentData) }
        reader.add(output)
        guard reader.startReading() else { throw URLError(.cannotDecodeContentData) }
        defer { reader.cancelReading() }
        var samples = Data()
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let buffer = CMSampleBufferGetDataBuffer(sample) else { continue }
            let n = CMBlockBufferGetDataLength(buffer)
            let start = samples.count
            guard n > 0, start+n <= 480*11025*4 else { throw URLError(.dataLengthExceedsMaximum) }
            samples.count += n
            let result = samples.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: n, destination: bytes.baseAddress!.advanced(by: start))
            }
            guard result == noErr else { throw URLError(.cannotDecodeContentData) }
        }
        guard reader.status == .completed, samples.count >= 18*11025*4 else { throw URLError(.cannotDecodeContentData) }
        return samples
    }
}

struct TVLoop: UIViewRepresentable {
    let id: String
    let wide: Bool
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
        func show(_ id: String, wide: Bool) {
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
                    if portrait && (size.width >= size.height || d.seconds > 30) { continue }
                    let queue = AVQueuePlayer()
                    queue.isMuted = true
                    queue.allowsExternalPlayback = false
                    self.video.videoGravity = wide && portrait ? .resizeAspect : .resizeAspectFill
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
    func updateUIView(_ uiView: Surface, context: Context) { uiView.show(id,wide:wide) }
    static func dismantleUIView(_ uiView: Surface, coordinator: ()) { uiView.clear() }
}
