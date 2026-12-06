import Foundation
import AVFoundation
import CoreMedia
import MediaToolbox
import CoreMotion
import Combine

private final class AudioBoostTapContext {
    var gain: Float
    var isFloat: Bool = true
    var bitsPerChannel: UInt32 = 32

    init(gain: Float) {
        self.gain = gain
    }
}

private let audioBoostTapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, tapStorageOut in
    tapStorageOut.pointee = clientInfo
}

private let audioBoostTapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    let storage = MTAudioProcessingTapGetStorage(tap)
    Unmanaged<AudioBoostTapContext>.fromOpaque(storage).release()
}

private let audioBoostTapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, processingFormat in
    let storage = MTAudioProcessingTapGetStorage(tap)
    let ctx = Unmanaged<AudioBoostTapContext>.fromOpaque(storage).takeUnretainedValue()
    let asbd = processingFormat.pointee
    ctx.isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
    ctx.bitsPerChannel = asbd.mBitsPerChannel
}

private let audioBoostTapProcess: MTAudioProcessingTapProcessCallback = { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        numberFrames,
        bufferListInOut,
        flagsOut,
        nil,
        numberFramesOut
    )
    guard status == noErr else { return }

    let storage = MTAudioProcessingTapGetStorage(tap)
    let ctx = Unmanaged<AudioBoostTapContext>.fromOpaque(storage).takeUnretainedValue()
    let gain = ctx.gain
    guard gain > 1.001, numberFramesOut.pointee > 0 else { return }

    let bufferList = UnsafeMutableAudioBufferListPointer(bufferListInOut)
    if ctx.isFloat && ctx.bitsPerChannel == 32 {
        for buffer in bufferList {
            guard let mData = buffer.mData else { continue }
            let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            guard sampleCount > 0 else { continue }
            let samples = mData.assumingMemoryBound(to: Float.self)
            for i in 0..<sampleCount {
                samples[i] = tanhf(samples[i] * gain)
            }
        }
    } else if !ctx.isFloat && ctx.bitsPerChannel == 16 {
        for buffer in bufferList {
            guard let mData = buffer.mData else { continue }
            let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Int16>.size
            guard sampleCount > 0 else { continue }
            let samples = mData.assumingMemoryBound(to: Int16.self)
            for i in 0..<sampleCount {
                let norm = Float(samples[i]) / 32768.0
                let limited = max(-1.0, min(1.0, tanhf(norm * gain)))
                samples[i] = Int16(limited * 32767.0)
            }
        }
    }
}

final class AudioSpatialEngine: ObservableObject {
    static let shared = AudioSpatialEngine()

    @Published private(set) var outputRouteName: String = "Loa thiết bị"
    @Published private(set) var outputPortType: String = "BuiltInSpeaker"
    @Published private(set) var isHeadphoneOutput: Bool = false
    @Published private(set) var isAirPlayOutput: Bool = false
    @Published private(set) var isSpatialEligibleRoute: Bool = false
    @Published private(set) var isHeadTrackingHardwareReady: Bool = false
    @Published private(set) var lastStatusMessage: String = "Sẵn sàng"

    private let motionManager = CMHeadphoneMotionManager()
    private var cancellables = Set<AnyCancellable>()
    private weak var activeBoostItem: AVPlayerItem?
    private var activeBoostContext: AudioBoostTapContext?
    private var boostAttachTask: Task<Void, Never>?

    private init() {
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshRouteDiagnostics()
            }
            .store(in: &cancellables)

        refreshRouteDiagnostics()
    }

    func configureAudioSession(for prefs: AppPreferences = .shared) {
        let session = AVAudioSession.sharedInstance()
        let mode: AVAudioSession.Mode
        switch prefs.soundProfile {
        case .cinema:
            mode = .moviePlayback
        case .dialogue:
            mode = .spokenAudio
        case .standard:
            mode = .default
        }

        do {
            try session.setCategory(.playback, mode: mode, policy: .longFormVideo, options: [])
            try session.setActive(true)
            lastStatusMessage = "AVAudioSession active (\(mode.rawValue))"
        } catch {
            do {
                try session.setCategory(.playback, mode: mode, options: [])
                try session.setActive(true)
                lastStatusMessage = "AVAudioSession fallback (\(mode.rawValue))"
            } catch {
                lastStatusMessage = "AudioSession error: \(error.localizedDescription)"
            }
        }

        refreshRouteDiagnostics()
    }

    func applySettings(to item: AVPlayerItem, player: AVPlayer, prefs: AppPreferences = .shared) {
        // Spatialization formats
        switch prefs.spatialAudioMode {
        case .off:
            item.allowedAudioSpatializationFormats = []
        case .fixed, .headTracked:
            item.allowedAudioSpatializationFormats = [.multichannel]
        case .automatic:
            item.allowedAudioSpatializationFormats = [.monoAndStereo, .multichannel]
        }

        // Pitch algorithm for fast playback & dialogue clarity
        switch prefs.pitchAlgorithm {
        case .spectral:
            item.audioTimePitchAlgorithm = .spectral
        case .timeDomain:
            item.audioTimePitchAlgorithm = .timeDomain
        }

        item.preferredForwardBufferDuration = prefs.forwardBufferSeconds
        applyVolumeBoost(to: item, player: player, prefs: prefs)

        // AirPlay external playback stays seamless when enabled
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
    }

    func applyVolumeBoost(to item: AVPlayerItem, player: AVPlayer, prefs: AppPreferences = .shared) {
        let pct = min(max(prefs.volumeBoostPct, 100), 300)
        if pct <= 100 || isAirPlayOutput {
            boostAttachTask?.cancel()
            boostAttachTask = nil
            if item.audioMix != nil {
                item.audioMix = nil
            }
            if activeBoostItem === item {
                activeBoostContext = nil
                activeBoostItem = nil
            }
            player.volume = Float(min(max(prefs.comfortGain, 0.25), 1.0))
            return
        }

        player.volume = 1.0
        let targetGain = Float(pct) / 100.0

        if activeBoostItem === item, let ctx = activeBoostContext, item.audioMix != nil {
            ctx.gain = targetGain
            return
        }

        if let audioTrack = item.tracks.compactMap({ $0.assetTrack }).first(where: { $0.mediaType == .audio }) {
            attachBoostTap(to: item, track: audioTrack, gain: targetGain)
            return
        }

        boostAttachTask?.cancel()
        boostAttachTask = Task { [weak self, weak item, weak player] in
            guard let strongItem = item else { return }
            let loadedTracks = try? await strongItem.asset.loadTracks(withMediaType: .audio)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self, weak strongItem, weak player] in
                guard let self = self,
                      let resolvedItem = strongItem,
                      let resolvedPlayer = player,
                      resolvedPlayer.currentItem === resolvedItem else { return }
                let latestPct = min(max(prefs.volumeBoostPct, 100), 300)
                guard latestPct > 100, !self.isAirPlayOutput else { return }
                let resolvedTrack = loadedTracks?.first ?? resolvedItem.tracks.compactMap({ $0.assetTrack }).first(where: { $0.mediaType == .audio })
                guard let audioTrack = resolvedTrack else {
                    // Fail silently back to 1.0 without breaking HLS/FairPlay audio
                    if resolvedItem.audioMix != nil {
                        resolvedItem.audioMix = nil
                    }
                    resolvedPlayer.volume = 1.0
                    return
                }
                self.attachBoostTap(to: resolvedItem, track: audioTrack, gain: Float(latestPct) / 100.0)
            }
        }
    }

    private func attachBoostTap(to item: AVPlayerItem, track: AVAssetTrack, gain: Float) {
        let context = AudioBoostTapContext(gain: gain)
        let retainedPtr = Unmanaged.passRetained(context).toOpaque()

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: retainedPtr,
            init: audioBoostTapInit,
            finalize: audioBoostTapFinalize,
            prepare: audioBoostTapPrepare,
            unprepare: nil,
            process: audioBoostTapProcess
        )

        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )

        guard status == noErr, let tap = tapOut else {
            Unmanaged<AudioBoostTapContext>.fromOpaque(retainedPtr).release()
            if item.audioMix != nil {
                item.audioMix = nil
            }
            return
        }

        let inputParams = AVMutableAudioMixInputParameters(track: track)
        inputParams.audioTapProcessor = tap
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]

        item.audioMix = audioMix
        activeBoostItem = item
        activeBoostContext = context
    }

    func refreshRouteDiagnostics() {
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs
        if let first = outputs.first {
            outputRouteName = first.portName
            outputPortType = first.portType.rawValue

            let headphonePorts: [AVAudioSession.Port] = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones, .usbAudio]
            isHeadphoneOutput = headphonePorts.contains(first.portType)
            isAirPlayOutput = (first.portType == .airPlay)
            isSpatialEligibleRoute = (first.portType == .bluetoothA2DP || first.portType == .headphones || first.portType == .builtInSpeaker)
        } else {
            outputRouteName = "Không rõ đầu ra"
            outputPortType = "Unknown"
            isHeadphoneOutput = false
            isAirPlayOutput = false
            isSpatialEligibleRoute = false
        }

        isHeadTrackingHardwareReady = motionManager.isDeviceMotionAvailable

        if isAirPlayOutput, let item = activeBoostItem {
            boostAttachTask?.cancel()
            boostAttachTask = nil
            if item.audioMix != nil {
                item.audioMix = nil
            }
            activeBoostContext = nil
            activeBoostItem = nil
        }
    }

    var activeSpatialSummary: String {
        let mode = AppPreferences.shared.spatialAudioMode
        if mode == .off {
            return "Stereo Gốc"
        }
        if isHeadTrackingHardwareReady && mode == .headTracked {
            return "Spatial • Head Tracked"
        }
        if isHeadphoneOutput {
            return "Apple Spatial (\(outputRouteName))"
        }
        if isAirPlayOutput {
            return "AirPlay Audio (\(outputRouteName))"
        }
        return mode.badge
    }
}
