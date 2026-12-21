import Foundation
import AVFoundation
import JavaScriptCore

// Use the same offline analysis and transition picker as the browser, without
// a WebView or network access from the JavaScript context.
struct TVJoin: Decodable {
    let start, end, cue, rate: Double
    let beats: Int?
    let hz, depth, split: Double?
    let pivot: Bool?

    func filter(_ track: AVAssetTrack, incoming: Bool) -> AVAudioMix? {
        let frequency = hz ?? 170
        let incomingBand = (split ?? 0) < 0 ? -1 : 1
        let band = pivot == true ? 0 : split == nil ? -1 : (incoming ? incomingBand : -incomingBand)
        let first = incoming ? cue : start
        let last = incoming ? cue + (end - start) * rate : end
        return MFTransitionMix(track, first, last, frequency, pivot == true ? 8 : (depth ?? 19),
                               Int32(band), Int32(beats ?? 0), incoming)
    }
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
