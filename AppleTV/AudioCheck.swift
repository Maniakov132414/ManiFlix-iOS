import Foundation
import AVFoundation

// Exercise real media decoding, tap processing and the bundled JS detector offline.
@main
struct AudioCheck {
    static let rate = 44100.0

    static func makeFile(_ path: URL, bpm: Int?) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let n = Int(rate) * (bpm == nil ? 6 : 36)
        let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n))!
        buffer.frameLength = buffer.frameCapacity
        let p = buffer.floatChannelData!
        for i in 0..<n {
            let t = Double(i)/rate
            if let bpm {
                let beats = t * Double(bpm) / 60
                let step = Int(beats)
                let f = t - Double(step)*60/Double(bpm)
                let hz = [261.63,329.63,392,523.25][step%4]
                let kick = sin(2 * Double.pi * (64*f + 3*(1-exp(-22*f)))) * exp(-16*f)
                let chord = cos(2 * Double.pi * f * hz) * exp(-5*f)
                let x = Float(kick * (step%4 == 0 ? 0.71 : 0.34) + 0.22*chord)
                p[0][i] = x
                p[1][i] = x
            } else {
                p[0][i] = Float(0.25 * sin(2 * Double.pi * 60*t))
                p[1][i] = Float(0.25 * sin(2 * Double.pi * 4000*t))
            }
        }
        let file = try AVAudioFile(forWriting:path,settings:[
            AVFormatIDKey:kAudioFormatMPEG4AAC, AVSampleRateKey:rate,
            AVNumberOfChannelsKey:2, AVEncoderBitRateKey:192000])
        try file.write(from:buffer)
    }

    static func checkTap(_ url: URL, plan: TVJoin, incoming: Bool) async throws {
        let asset = AVURLAsset(url:url)
        let tracks = try await asset.loadTracks(withMediaType:.audio)
        let reader = try AVAssetReader(asset:asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks:tracks,audioSettings:[
            AVFormatIDKey:kAudioFormatLinearPCM, AVLinearPCMIsFloatKey:true,
            AVLinearPCMBitDepthKey:32, AVLinearPCMIsNonInterleaved:false,
            AVNumberOfChannelsKey:2, AVSampleRateKey:rate])
        output.audioMix = plan.filter(tracks[0],incoming:incoming)
        precondition(output.audioMix != nil && reader.canAdd(output))
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? URLError(.cannotDecodeContentData) }
        var power = Array(repeating:[0.0,0.0],count:6)
        while let block = output.copyNextSampleBuffer() {
            let first = Int((block.presentationTimeStamp.seconds*rate).rounded())
            let length = CMSampleBufferGetNumSamples(block)
            var data = [Float](repeating:0,count:2*length)
            let status = data.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(block)!,atOffset:0,
                    dataLength:bytes.count,destination:bytes.baseAddress!)
            }
            precondition(status == noErr)
            for i in 0..<length {
                let second = (i+first)/Int(rate)
                if !power.indices.contains(second) { continue }
                for channel in 0...1 {
                    let x = Double(data[2*i+channel])
                    power[second][channel] += x*x
                }
            }
        }
        precondition(reader.status == .completed)
        let active = incoming ? 1 : 4
        let cut = incoming ? 1 : 0
        let ratio = (0...1).map { power[active][$0]/power[0][$0] }
        print("tap", incoming ? "in" : "out", "relative power 60Hz / 4kHz",ratio)
        precondition(ratio[cut] < 0.15 && abs(ratio[1-cut]-1)<0.10, "Incorrect EQ exchange")
        for channel in 0...1 { precondition(abs(power[5][channel]/power[0][channel]-1)<0.10) }
    }

    static func main() async throws {
        setbuf(stdout,nil)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let tones = dir.appendingPathComponent("tones.m4a")
        try makeFile(tones,bpm:nil)
        let plan = TVJoin(start:1,end:5,cue:1,rate:1,beats:nil,hz:450,depth:18,split:0.6,pivot:nil)
        try await checkTap(tones,plan:plan,incoming:false)
        try await checkTap(tones,plan:plan,incoming:true)
        let a = dir.appendingPathComponent("first.m4a"), b = dir.appendingPathComponent("second.m4a")
        try makeFile(a,bpm:120)
        try makeFile(b,bpm:123)
        guard let join = try await TVJoin.plan(a,b,after:4) else { fatalError("Missing tempo transition") }
        print("AutoMix",join)
        precondition(join.beats != nil && abs(join.rate-120.0/123)<0.01)
        precondition(join.start > 24 && join.end <= 36.1)
        print("TRANSITION_AUDIO_OK")
    }
}
