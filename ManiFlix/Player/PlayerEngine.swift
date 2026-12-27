import Foundation
import AVFoundation
import AVKit
import CoreImage
import CoreMedia
import MediaPlayer
import QuartzCore
import Combine
import UIKit
import SwiftUI

enum PlayerAspectMode: String, CaseIterable {
    case fitSafe
    case ratio16x9
    case ratio18x9
    case ratio4x3
    case ratio21x9
    case edgeFill
    case stretchFull
    case freeCustom

    var title: String {
        switch self {
        case .fitSafe: return "Gốc"
        case .ratio16x9: return "16:9"
        case .ratio18x9: return "18:9"
        case .ratio4x3: return "4:3"
        case .ratio21x9: return "21:9"
        case .edgeFill: return "Tràn viền"
        case .stretchFull: return "Kéo đầy"
        case .freeCustom: return "Tự do"
        }
    }

    var explicitRatio: CGFloat? {
        switch self {
        case .ratio16x9: return 16.0 / 9.0
        case .ratio18x9: return 18.0 / 9.0
        case .ratio4x3: return 4.0 / 3.0
        case .ratio21x9: return 21.0 / 9.0
        case .fitSafe, .edgeFill, .stretchFull, .freeCustom: return nil
        }
    }

    var layerGravity: AVLayerVideoGravity {
        switch self {
        case .fitSafe, .freeCustom: return .resizeAspect
        case .ratio16x9, .ratio18x9, .ratio4x3, .ratio21x9, .stretchFull: return .resize
        case .edgeFill: return .resizeAspectFill
        }
    }
}

struct SubtitleTrackOption: Identifiable, Hashable {
    let id: String
    let name: String
}

@MainActor
final class PlayerEngine: NSObject, ObservableObject {
    @Published var movie: MovieDetail
    @Published var servers: [EpisodeServer]
    @Published var serverIndex: Int
    @Published var episodeIndex: Int

    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = true
    @Published var isFailed: Bool = false
    @Published var errorMessage: String = ""
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var bufferedAhead: Double = 0
    @Published var playbackRate: Float = 1.0
    @Published var currentSourceLabel: String = "HLS"
    @Published var activeStreamURL: String = ""
    @Published var adMarkers: [AdMarker] = []
    @Published var activeSkipPrompt: AdMarker?
    @Published var activeOutroPrompt: AdMarker?
    @Published var undoSkipTime: Double?
    @Published var statusToast: String?
    @Published var isPiPActive: Bool = false
    @Published var isPiPPossible: Bool = false
    @Published var aspectMode: PlayerAspectMode = .fitSafe
    @Published var videoGravity: AVLayerVideoGravity = .resizeAspect
    @Published var customZoom: Double = 1.0 {
        didSet {
            let clamped = min(max(customZoom, 0.5), 2.0)
            if clamped != customZoom { customZoom = clamped; return }
            UserDefaults.standard.set(customZoom, forKey: "player.customZoom")
        }
    }
    @Published var customScaleX: Double = 1.0 {
        didSet {
            let clamped = min(max(customScaleX, 0.5), 2.0)
            if clamped != customScaleX { customScaleX = clamped; return }
            UserDefaults.standard.set(customScaleX, forKey: "player.customScaleX")
        }
    }
    @Published var customScaleY: Double = 1.0 {
        didSet {
            let clamped = min(max(customScaleY, 0.5), 2.0)
            if clamped != customScaleY { customScaleY = clamped; return }
            UserDefaults.standard.set(customScaleY, forKey: "player.customScaleY")
        }
    }
    @Published var customAspectRatio: Double = 0.0 {
        didSet {
            let clamped = customAspectRatio <= 0 ? 0.0 : min(max(customAspectRatio, 1.0), 2.6)
            if clamped != customAspectRatio { customAspectRatio = clamped; return }
            UserDefaults.standard.set(customAspectRatio, forKey: "player.customAspectRatio")
        }
    }
    @Published var flipHorizontal: Bool = false
    @Published var flipVertical: Bool = false
    @Published private(set) var audioChoices: [String] = []
    @Published private(set) var audioIndex = -1
    private var preferredAudioCode: String?
    @Published var availableSubtitles: [SubtitleTrackOption] = []
    @Published var selectedSubtitleId: String = "off"
    @Published var hasEngSub: Bool = false
    private var subtitleOptionsMap: [String: AVMediaSelectionOption] = [:]
    var closingExplicitly: Bool = false

    let player = AVPlayer()
    let subtitleClock = SubtitleClock()
    let playerLayer = AVPlayerLayer()

    private var pipController: AVPictureInPictureController?
    private var pipPossibleObserver: NSKeyValueObservation?
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var bufferObserver: NSKeyValueObservation?
    private var stallTimer: Task<Void, Never>?
    private var undoClearTask: Task<Void, Never>?
    private var promptAutoHideTask: Task<Void, Never>?
    private var shownPromptIds = Set<String>()
    private var endObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var hasDetachedLayerForBackground: Bool = false
    private var artworkImage: UIImage?
    private var fillArtworkImage: UIImage?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var latestLiveFrameImage: UIImage?
    private var lastLiveFramePushAt: CFTimeInterval = 0
    private lazy var liveFrameCIContext = CIContext(options: [.useSoftwareRenderer: false])
    private var remoteBindings: [(MPRemoteCommand, Any)] = []
    private var usingCleanSource = true
    private var didFailoverThisEpisode = false
    private var triedServerIndices: Set<Int> = []
    private var lastSavedProgressTimestamp: Double = -999
    private var skippedCutIds = Set<String>()
    private var dismissedSkipIds = Set<String>()
    private var userSeekedInsideAdIds = Set<String>()
    private var lastPlayPosSec: Double = 0
    private var pendingResumeSeconds: Double

    init(movie: MovieDetail, servers: [EpisodeServer], serverIndex: Int, episodeIndex: Int, resumeTime: Double) {
        self.movie = movie
        self.servers = servers
        self.serverIndex = serverIndex
        self.episodeIndex = episodeIndex
        self.pendingResumeSeconds = resumeTime
        super.init()

        let ud = UserDefaults.standard
        if let savedModeRaw = ud.string(forKey: "player.aspectMode"),
           let savedMode = PlayerAspectMode(rawValue: savedModeRaw) {
            self.aspectMode = savedMode
        }
        if ud.object(forKey: "player.customZoom") != nil {
            self.customZoom = min(max(ud.double(forKey: "player.customZoom"), 0.5), 2.0)
        }
        if ud.object(forKey: "player.customScaleX") != nil {
            self.customScaleX = min(max(ud.double(forKey: "player.customScaleX"), 0.5), 2.0)
        }
        if ud.object(forKey: "player.customScaleY") != nil {
            self.customScaleY = min(max(ud.double(forKey: "player.customScaleY"), 0.5), 2.0)
        }
        if ud.object(forKey: "player.customAspectRatio") != nil {
            let r = ud.double(forKey: "player.customAspectRatio")
            self.customAspectRatio = r <= 0 ? 0.0 : min(max(r, 1.0), 2.6)
        }

        playerLayer.player = player
        syncVideoGravity()

        AudioSpatialEngine.shared.configureAudioSession()
        configurePiPController()
        configureRemoteCommands()
        configureBackgroundLifecycleObservers()
        preloadPosterArtwork()
        loadCurrentEpisode()
    }

    deinit {
        if let bgObs = backgroundObserver { NotificationCenter.default.removeObserver(bgObs) }
        if let fgObs = foregroundObserver { NotificationCenter.default.removeObserver(fgObs) }
        if let endObs = endObserver { NotificationCenter.default.removeObserver(endObs) }
    }

    private func configureBackgroundLifecycleObservers() {
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if AppPreferences.shared.lockScreenBackgroundPlayback && !self.isPiPActive && self.isPlaying {
                    if let snap = self.captureCurrentVideoFrame() {
                        self.latestLiveFrameImage = snap
                        self.lastLiveFramePushAt = CACurrentMediaTime()
                    }
                    self.hasDetachedLayerForBackground = true
                    self.playerLayer.player = nil
                    self.updateNowPlayingInfo(syncActivity: true)
                } else if !self.isPiPActive && self.isPlaying {
                    self.player.pause()
                    self.isPlaying = false
                    self.updateNowPlayingInfo(syncActivity: true)
                }
            }
        }

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if self.hasDetachedLayerForBackground || self.playerLayer.player !== self.player {
                    self.hasDetachedLayerForBackground = false
                    self.playerLayer.player = self.player
                    self.syncVideoGravity()
                }
                self.updateNowPlayingInfo(syncActivity: self.isPlaying)
            }
        }
    }

    var currentEpisode: EpisodeItem? {
        servers[safe: serverIndex]?.server_data[safe: episodeIndex]
    }

    var hasPreviousEpisode: Bool {
        episodeIndex > 0
    }

    var hasNextEpisode: Bool {
        let count = servers[safe: serverIndex]?.server_data.count ?? 0
        return episodeIndex + 1 < count
    }

    private func configurePiPController() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let pip = AVPictureInPictureController(playerLayer: playerLayer)
        pip?.delegate = self
        if #available(iOS 14.2, *) {
            pip?.canStartPictureInPictureAutomaticallyFromInline = AppPreferences.shared.autoPiP
        }
        self.pipController = pip
        self.isPiPPossible = pip?.isPictureInPicturePossible ?? true

        pipPossibleObserver = pip?.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] ctrl, _ in
            Task { @MainActor in
                self?.isPiPPossible = ctrl.isPictureInPicturePossible
            }
        }
    }

    func syncAutoPiPPreference() {
        if #available(iOS 14.2, *) {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = AppPreferences.shared.autoPiP
        }
    }

    var effectiveLayerGravity: AVLayerVideoGravity {
        if aspectMode == .freeCustom && customAspectRatio > 0 {
            return .resize
        }
        return aspectMode.layerGravity
    }

    func syncVideoGravity() {
        let g = effectiveLayerGravity
        videoGravity = g
        playerLayer.videoGravity = g
    }

    func updateAspectMode(_ mode: PlayerAspectMode) {
        aspectMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "player.aspectMode")
        syncVideoGravity()
    }

    func resetCustomAspect() {
        customZoom = 1.0
        customScaleX = 1.0
        customScaleY = 1.0
        customAspectRatio = 0.0
        syncVideoGravity()
        showToast("Đã đặt lại tỉ lệ tự do")
    }

    func cycleAspectMode() {
        let all = PlayerAspectMode.allCases
        if let idx = all.firstIndex(of: aspectMode) {
            let next = all[(idx + 1) % all.count]
            updateAspectMode(next)
            showToast("Tỉ lệ: \(next.title)")
        }
    }

    func markClosingExplicitly() {
        closingExplicitly = true
        player.pause()
        isPlaying = false
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
    }

    func togglePiP() {
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }

    func loadCurrentEpisode(resetFailover: Bool = true) {
        cleanupObservers()
        if resetFailover {
            triedServerIndices = [serverIndex]
        }
        isFailed = false
        errorMessage = ""
        isBuffering = true
        activeSkipPrompt = nil
        activeOutroPrompt = nil
        undoSkipTime = nil
        skippedCutIds.removeAll()
        dismissedSkipIds.removeAll()
        shownPromptIds.removeAll()
        userSeekedInsideAdIds.removeAll()
        lastPlayPosSec = 0
        didFailoverThisEpisode = false
        audioChoices = []
        audioIndex = -1
        availableSubtitles = []
        subtitleOptionsMap = [:]
        selectedSubtitleId = "off"
        hasEngSub = false

        guard let ep = currentEpisode else {
            isFailed = true
            isBuffering = false
            errorMessage = "Không tìm thấy tập phim."
            return
        }

        usingCleanSource = true
        startPlaybackStream(for: ep, useClean: true)

        let epKey = ep.slug.isEmpty ? "\(episodeIndex)" : ep.slug
        let titleHint = (movie.origin_name?.isEmpty == false ? movie.origin_name : movie.name) ?? movie.name
        Task {
            if let ads = try? await ManiFlixAPI.shared.fetchAdsMarkers(slug: movie.slug, ep: epKey, titleHint: titleHint) {
                self.adMarkers = ads.markers ?? []
            } else {
                self.adMarkers = []
            }
        }
    }

    private func startPlaybackStream(for ep: EpisodeItem, useClean: Bool) {
        cleanupObservers()
        isFailed = false
        isBuffering = true
        let rawM3U8 = ep.link_m3u8?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawM3U8.isEmpty else {
            didFailoverThisEpisode = true
            tryFailoverStream(for: ep, reason: "Tập này chưa có luồng phát HLS.")
            return
        }

        let isServerPrewrapped = rawM3U8.contains("/api/hls-master/")
            || rawM3U8.contains("/api/ani-master/")
            || rawM3U8.contains("/api/hls-src/")
            || rawM3U8.contains("/api/clean-m3u8")
        let isVsmov = rawM3U8.contains("#vsmov.m3u8")
        let resolvedURL: URL?
        if isServerPrewrapped, var comps = URLComponents(string: rawM3U8) {
            var q = comps.queryItems ?? []
            if !q.contains(where: { $0.name == "sub" }) {
                q.append(URLQueryItem(name: "sub", value: AppPreferences.shared.defaultSubtitleLang))
            }
            if !useClean && !q.contains(where: { $0.name == "ap" }) {
                q.append(URLQueryItem(name: "ap", value: "1"))
            }
            comps.queryItems = q
            resolvedURL = comps.url
            currentSourceLabel = useClean ? "Trực tiếp" : "Dự phòng (Proxy)"
        } else if useClean, let clean = ManiFlixAPI.shared.cleanM3U8URL(from: rawM3U8) {
            resolvedURL = clean
            currentSourceLabel = "Chuẩn"
        } else if isVsmov {
            resolvedURL = ManiFlixAPI.shared.cleanM3U8URL(from: rawM3U8, extraParams: ["ap": "1"])
            currentSourceLabel = "Dự phòng (Proxy)"
        } else {
            resolvedURL = URL(string: rawM3U8)
            currentSourceLabel = "Dự phòng"
        }

        guard let url = resolvedURL else {
            didFailoverThisEpisode = true
            tryFailoverStream(for: ep, reason: "Địa chỉ luồng phát không hợp lệ.")
            return
        }

        activeStreamURL = url.absoluteString
        latestLiveFrameImage = nil
        lastLiveFramePushAt = 0
        let asset = AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": [
                "User-Agent": "ManiFlix/3.6.10 (iPhone; iOS 18.0)"
            ]
        ])
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        item.add(output)
        self.videoOutput = output
        AudioSpatialEngine.shared.applySettings(to: item, player: player)
        applySubtitleStyle(to: item)
        item.preferredForwardBufferDuration = 8
        player.automaticallyWaitsToMinimizeStalling = true

        subtitleClock.attach(item)
        player.replaceCurrentItem(with: item)
        attachItemObservers(item: item)
        player.play()
        player.rate = playbackRate
        isPlaying = true
        updateNowPlayingInfo(syncActivity: true)

        scheduleFailoverWatchdog(for: ep)
    }

    private func scheduleFailoverWatchdog(for ep: EpisodeItem) {
        stallTimer?.cancel()
        stallTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            if self.isBuffering && self.currentTime < 0.5 {
                self.tryFailoverStream(for: ep, reason: "Đang đổi sang nguồn dự phòng...")
            }
        }
    }

    private func tryFailoverStream(for ep: EpisodeItem, reason: String) {
        triedServerIndices.insert(serverIndex)
        let rawM3U8 = ep.link_m3u8?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !didFailoverThisEpisode && !rawM3U8.contains("/api/") {
            didFailoverThisEpisode = true
            usingCleanSource.toggle()
            showToast(usingCleanSource ? "Đổi sang nguồn lọc quảng cáo" : "Đổi sang nguồn gốc")
            startPlaybackStream(for: ep, useClean: usingCleanSource)
            return
        }

        let targetSlug = ep.slug.trimmingCharacters(in: .whitespacesAndNewlines)
        for nextIdx in servers.indices where !triedServerIndices.contains(nextIdx) {
            let candidateList = servers[nextIdx].server_data
            guard !candidateList.isEmpty else { continue }
            let nextEpIdx: Int
            if !targetSlug.isEmpty,
               let matchedIdx = candidateList.firstIndex(where: { $0.slug.trimmingCharacters(in: .whitespacesAndNewlines) == targetSlug }) {
                nextEpIdx = matchedIdx
            } else {
                nextEpIdx = min(max(0, episodeIndex), candidateList.count - 1)
            }
            triedServerIndices.insert(nextIdx)
            serverIndex = nextIdx
            episodeIndex = nextEpIdx
            didFailoverThisEpisode = false
            usingCleanSource = true
            showToast("Đang chuyển sang \(servers[nextIdx].server_name)...")
            startPlaybackStream(for: candidateList[nextEpIdx], useClean: true)
            return
        }

        isFailed = true
        isBuffering = false
        errorMessage = reason
    }

    private func attachItemObservers(item: AVPlayerItem) {
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor in
                guard let self = self, self.player.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.isBuffering = false
                    self.stallTimer?.cancel()
                    let dur = observedItem.duration.seconds
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                    }
                    self.refreshAudioChoices(for: observedItem)
                    if let group = observedItem.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
                        var opts: [SubtitleTrackOption] = []
                        var map: [String: AVMediaSelectionOption] = [:]
                        for (idx, opt) in group.options.enumerated() {
                            let code = (opt.extendedLanguageTag ?? opt.locale?.languageCode ?? "").lowercased()
                            let rawTitle = opt.displayName
                            let lower = rawTitle.lowercased()
                            let isVi = code.hasPrefix("vi") || lower.contains("việt") || lower.contains("viet")
                            let isEn = code.hasPrefix("en") || lower.contains("english") || lower.contains("anh")
                            let cleanName = isVi ? "Tiếng Việt" : (isEn ? "English" : rawTitle)
                            let id = "\(idx)_\(code.isEmpty ? cleanName : code)"
                            opts.append(SubtitleTrackOption(id: id, name: cleanName))
                            map[id] = opt
                        }
                        let viEn = opts.filter { $0.name == "Tiếng Việt" || $0.name == "English" }
                        self.availableSubtitles = viEn.isEmpty ? opts : viEn
                        self.subtitleOptionsMap = map
                        let allViOnly = !opts.isEmpty && opts.allSatisfy { $0.name == "Tiếng Việt" }
                        self.hasEngSub = opts.contains(where: { $0.name == "English" }) ||
                            (!allViOnly && !opts.isEmpty && (self.movie.sub_langs ?? []).contains(where: { $0.lowercased().hasPrefix("en") }))

                        let pref = AppPreferences.shared.defaultSubtitleLang.lowercased()
                        if pref == "off" {
                            observedItem.select(nil, in: group)
                            self.selectedSubtitleId = "off"
                        } else {
                            let targetName = pref == "en" ? "English" : "Tiếng Việt"
                            let chosen = self.availableSubtitles.first(where: { $0.name == targetName }) ?? self.availableSubtitles.first
                            if let chosen = chosen, let avOpt = map[chosen.id] {
                                observedItem.select(avOpt, in: group)
                                self.selectedSubtitleId = chosen.id
                            } else {
                                observedItem.select(nil, in: group)
                                self.selectedSubtitleId = "off"
                            }
                        }
                    } else {
                        self.availableSubtitles = []
                        self.subtitleOptionsMap = [:]
                        self.selectedSubtitleId = "off"
                        self.hasEngSub = false
                    }
                    if self.pendingResumeSeconds > 3 {
                        let limit = dur.isFinite ? max(0, dur - 10) : self.pendingResumeSeconds
                        let target = min(self.pendingResumeSeconds, limit)
                        self.pendingResumeSeconds = 0
                        self.seek(to: target)
                        self.showToast("Phát tiếp từ \(Self.formatTime(target))")
                    }
                    self.applySubtitleStyle(to: observedItem)
                    AudioSpatialEngine.shared.applyVolumeBoost(to: observedItem, player: self.player)
                    self.updateNowPlayingInfo(syncActivity: true)
                case .failed:
                    let desc = observedItem.error?.localizedDescription ?? "Không tải được luồng phát"
                    if let ep = self.currentEpisode {
                        self.tryFailoverStream(for: ep, reason: desc)
                    } else {
                        self.isFailed = true
                        self.isBuffering = false
                        self.errorMessage = desc
                    }
                default:
                    break
                }
            }
        }

        bufferObserver = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.isBuffering = !observedItem.isPlaybackLikelyToKeepUp
                if let range = observedItem.loadedTimeRanges.first?.timeRangeValue {
                    let loadedEnd = CMTimeGetSeconds(range.start) + CMTimeGetSeconds(range.duration)
                    self.bufferedAhead = max(0, loadedEnd - self.currentTime)
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self = self else { return }
                let sec = time.seconds
                if sec.isFinite {
                    self.currentTime = sec
                    if let dur = self.player.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                        self.duration = dur
                    }
                    if self.isBuffering && sec > 0.2 && (self.player.currentItem?.isPlaybackLikelyToKeepUp ?? false) {
                        self.isBuffering = false
                    }
                    self.evaluateAdAndIntroMarkers(at: sec)
                    self.maybeSyncHistory(at: sec)
                    if self.isPlaying && !self.isBuffering && (CACurrentMediaTime() - self.lastLiveFramePushAt) >= 2.5 {
                        if let frame = self.captureCurrentVideoFrame() {
                            self.latestLiveFrameImage = frame
                            self.lastLiveFramePushAt = CACurrentMediaTime()
                            self.updateNowPlayingInfo(syncActivity: true)
                        }
                    }
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.isPlaying = false
                if AppPreferences.shared.autoNextEpisode && self.hasNextEpisode {
                    self.nextEpisode()
                }
            }
        }
    }

    var currentSubtitleShortLabel: String {
        if selectedSubtitleId == "off" { return "Phụ đề" }
        if let cur = availableSubtitles.first(where: { $0.id == selectedSubtitleId }) {
            if cur.name == "Tiếng Việt" { return "VI" }
            if cur.name == "English" { return "EN" }
            return cur.name
        }
        return "Phụ đề"
    }

    private func refreshAudioChoices(for item: AVPlayerItem) {
        audioChoices = []
        audioIndex = -1
        guard let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) else { return }
        let options = group.options
        audioChoices = options.map { option in
            let tag = option.extendedLanguageTag ?? option.locale?.languageCode ?? ""
            let language = Locale(identifier: "vi").localizedString(forLanguageCode: String(tag.prefix(2)))
            if let language = language, !tag.isEmpty, language.lowercased() != option.displayName.lowercased() {
                return language + " · " + option.displayName
            }
            return option.displayName
        }
        if let code = preferredAudioCode, let match = options.first(where: { $0.extendedLanguageTag == code }) {
            item.select(match, in: group)
            audioIndex = options.firstIndex(of: match) ?? -1
        } else if let selected = item.currentMediaSelection.selectedMediaOption(in: group) {
            audioIndex = options.firstIndex(of: selected) ?? -1
        }
    }

    func selectAudio(at index: Int) {
        guard let item = player.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible),
              group.options.indices.contains(index), audioChoices.indices.contains(index) else { return }
        let option = group.options[index]
        item.select(option, in: group)
        preferredAudioCode = option.extendedLanguageTag
        audioIndex = index
        showToast(audioChoices[index])
    }

    func selectSubtitle(id: String) {
        guard let item = player.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) else {
            showToast("Tập này không có phụ đề rời")
            return
        }
        if id == "off" {
            item.select(nil, in: group)
            selectedSubtitleId = "off"
            showToast("Đã tắt phụ đề")
        } else if let avOpt = subtitleOptionsMap[id] {
            item.select(avOpt, in: group)
            selectedSubtitleId = id
            applySubtitleStyle(to: item)
            let label = availableSubtitles.first(where: { $0.id == id })?.name ?? "Phụ đề"
            showToast("Phụ đề: \(label)")
        }
    }

    func applySubtitleStyle(to targetItem: AVPlayerItem? = nil) {
        guard let item = targetItem ?? player.currentItem else { return }
        let prefs = AppPreferences.shared

        let uiColor = UIColor(Color(hex: prefs.subtitleColorHex))
        var r: CGFloat = 1.0
        var g: CGFloat = 1.0
        var b: CGFloat = 1.0
        var a: CGFloat = 1.0
        if !uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var white: CGFloat = 1.0
            if uiColor.getWhite(&white, alpha: &a) {
                r = white; g = white; b = white
            }
        }

        let fontScale = Double(min(max(prefs.subtitleScale, 60), 200))
        let verticalPct: Double = {
            switch prefs.subtitlePosition {
            case .low: return 92.0
            case .mid: return 85.0
            case .high: return 74.0
            }
        }()

        var attrs: [String: Any] = [
            kCMTextMarkupAttribute_RelativeFontSize as String: fontScale,
            kCMTextMarkupAttribute_ForegroundColorARGB as String: [1.0, Double(r), Double(g), Double(b)],
            kCMTextMarkupAttribute_BoldStyle as String: (prefs.subtitleBold ? kCFBooleanTrue! : kCFBooleanFalse!),
            kCMTextMarkupAttribute_OrthogonalLinePositionPercentageRelativeToWritingDirection as String: verticalPct
        ]
        if !prefs.subtitleFontFamily.isEmpty {
            attrs[kCMTextMarkupAttribute_FontFamilyName as String] = prefs.subtitleFontFamily
        }

        switch prefs.subtitleStyle {
        case .outline:
            attrs[kCMTextMarkupAttribute_CharacterEdgeStyle as String] = kCMTextMarkupCharacterEdgeStyle_Uniform
            attrs[kCMTextMarkupAttribute_BackgroundColorARGB as String] = [0.0, 0.0, 0.0, 0.0]
        case .shadow:
            attrs[kCMTextMarkupAttribute_CharacterEdgeStyle as String] = kCMTextMarkupCharacterEdgeStyle_DropShadow
            attrs[kCMTextMarkupAttribute_BackgroundColorARGB as String] = [0.0, 0.0, 0.0, 0.0]
        case .box55:
            attrs[kCMTextMarkupAttribute_CharacterEdgeStyle as String] = kCMTextMarkupCharacterEdgeStyle_None
            attrs[kCMTextMarkupAttribute_BackgroundColorARGB as String] = [0.55, 0.0, 0.0, 0.0]
        case .box85:
            attrs[kCMTextMarkupAttribute_CharacterEdgeStyle as String] = kCMTextMarkupCharacterEdgeStyle_None
            attrs[kCMTextMarkupAttribute_BackgroundColorARGB as String] = [0.85, 0.0, 0.0, 0.0]
        }

        if let rule = AVTextStyleRule(textMarkupAttributes: attrs) {
            item.textStyleRules = [rule]
        }
    }

    func effectiveEnd(for marker: AdMarker) -> Double {
        if marker.openEnd == true && duration > marker.start {
            return duration
        }
        return marker.end
    }

    var filteredTimelineMarkers: [AdMarker] {
        adMarkers.filter { m in
            let endSec = effectiveEnd(for: m)
            guard endSec > m.start else { return false }
            if m.type == "outro" && m.start < 30 { return false }
            let cap = duration > 0 ? min(420.0, duration * 0.45) : 420.0
            return (endSec - m.start) <= cap
        }
    }

    private func evaluateAdAndIntroMarkers(at sec: Double) {
        let prefs = AppPreferences.shared
        let validMarkers = filteredTimelineMarkers

        for m in validMarkers where (m.type == "ad" || m.mode == "cut") {
            let endSec = effectiveEnd(for: m)
            if sec < m.start - 1 || sec >= endSec {
                userSeekedInsideAdIds.remove(m.id)
            } else if abs(sec - lastPlayPosSec) > 3.5 && sec > m.start + 1.5 && sec < endSec {
                userSeekedInsideAdIds.insert(m.id)
            }
        }

        // 1. Auto-cut Ads (only at boundary or normal playback progression, matching watch.html)
        if prefs.autoCutAds {
            for marker in validMarkers {
                let endSec = effectiveEnd(for: marker)
                let mode = marker.mode ?? (marker.type == "ad" ? "cut" : (marker.type == "credit" ? "mark" : "skip"))
                if mode == "cut" && !userSeekedInsideAdIds.contains(marker.id) && !skippedCutIds.contains(marker.id) {
                    let atEntry = sec >= marker.start && sec < min(endSec, marker.start + 1.2)
                    let crossedStart = lastPlayPosSec < marker.start && sec >= marker.start && sec < endSec
                    if atEntry || crossedStart {
                        skippedCutIds.insert(marker.id)
                        lastPlayPosSec = endSec + 0.1
                        seek(to: endSec + 0.1, programmatic: true)
                        showToast("Đã bỏ qua quảng cáo")
                        return
                    }
                }
            }
        }
        lastPlayPosSec = sec

        // 2. Intro / Recap (strictly type != "outro", visible throughout entire [start, end) window)
        var foundIntro: AdMarker? = nil
        if prefs.introSkipBehavior != .off {
            for marker in validMarkers {
                let mode = marker.mode ?? (marker.type == "ad" ? "cut" : (marker.type == "credit" ? "mark" : "skip"))
                guard mode == "skip" && marker.type != "outro" else { continue }
                let endSec = effectiveEnd(for: marker)
                if sec >= marker.start && sec < endSec {
                    if prefs.introSkipBehavior == .auto && !skippedCutIds.contains(marker.id) {
                        skippedCutIds.insert(marker.id)
                        recordUndoAnchor(previousTime: sec)
                        seek(to: endSec + 0.1, programmatic: true)
                        return
                    } else if !dismissedSkipIds.contains(marker.id) && !skippedCutIds.contains(marker.id) {
                        foundIntro = marker
                        break
                    }
                } else if sec < marker.start {
                    shownPromptIds.remove(marker.id)
                }
            }
        }

        promptAutoHideTask?.cancel()
        if activeSkipPrompt?.id != foundIntro?.id {
            activeSkipPrompt = foundIntro
        }

        // 3. Outro / Credits window
        var foundOutro: AdMarker? = nil
        if prefs.introSkipBehavior != .off {
            for marker in validMarkers where marker.type == "outro" {
                let mode = marker.mode ?? "skip"
                guard mode != "mark" else { continue }
                let endSec = effectiveEnd(for: marker)
                if sec >= marker.start && sec < endSec - 0.5 && !dismissedSkipIds.contains(marker.id) {
                    foundOutro = marker
                    break
                }
            }
        }
        activeOutroPrompt = foundOutro
    }

    private func scheduleIntroPromptAutoHide(for markerId: String) {
        promptAutoHideTask?.cancel()
        promptAutoHideTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            if self.activeSkipPrompt?.id == markerId {
                self.activeSkipPrompt = nil
            }
        }
    }

    private func recordUndoAnchor(previousTime: Double) {
        undoSkipTime = previousTime
        undoClearTask?.cancel()
        undoClearTask = Task {
            try? await Task.sleep(nanoseconds: 5_500_000_000)
            guard !Task.isCancelled else { return }
            self.undoSkipTime = nil
        }
    }

    func undoLastSkip() {
        guard let prev = undoSkipTime else { return }
        undoSkipTime = nil
        seek(to: prev)
        showToast("Đã hoàn tác vị trí trước khi bỏ qua")
    }

    private func maybeSyncHistory(at sec: Double) {
        guard sec > 5, duration > 10 else { return }
        if abs(sec - lastSavedProgressTimestamp) >= 12 {
            lastSavedProgressTimestamp = sec
            updateNowPlayingInfo(syncActivity: true)
            let epName = currentEpisode?.name ?? "Tập \(episodeIndex + 1)"
            Task {
                await AppState.shared.recordProgress(
                    movie: movie,
                    episodeIndex: episodeIndex,
                    episodeName: epName,
                    currentTime: sec,
                    duration: duration
                )
            }
        }
    }

    private func configureRemoteCommands() {
        guard remoteBindings.isEmpty else { return }
        func bind(_ command: MPRemoteCommand, _ handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            remoteBindings.append((command, command.addTarget(handler: handler)))
        }
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        bind(center.playCommand) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, !self.isPlaying else { return }
                self.togglePlayPause()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        bind(center.pauseCommand) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.isPlaying else { return }
                self.togglePlayPause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        bind(center.togglePlayPauseCommand) { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: AppPreferences.shared.doubleTapSeekSeconds)]
        bind(center.skipForwardCommand) { [weak self] _ in
            Task { @MainActor in
                self?.seekRelative(Double(AppPreferences.shared.doubleTapSeekSeconds))
            }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: AppPreferences.shared.doubleTapSeekSeconds)]
        bind(center.skipBackwardCommand) { [weak self] _ in
            Task { @MainActor in
                self?.seekRelative(-Double(AppPreferences.shared.doubleTapSeekSeconds))
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        bind(center.changePlaybackPositionCommand) { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in
                self?.seek(to: posEvent.positionTime)
            }
            return .success
        }
    }

    private func preloadPosterArtwork() {
        guard let url = movie.displayPosterURL else { return }
        if let cached = ImageCacheStore.shared.image(for: url) {
            self.artworkImage = cached
            self.fillArtworkImage = Self.makeSquareFillArtwork(from: cached, size: 1024)
            updateNowPlayingInfo(syncActivity: isPlaying)
            return
        }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let img = UIImage(data: data) {
                self.artworkImage = img
                self.fillArtworkImage = Self.makeSquareFillArtwork(from: img, size: 1024)
                self.updateNowPlayingInfo(syncActivity: self.isPlaying)
            }
        }
    }

    private static func makeSquareFillArtwork(from image: UIImage, size: CGFloat = 1024) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true
        let targetSize = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            let imgSize = image.size
            guard imgSize.width > 0, imgSize.height > 0 else { return }
            let scale = max(size / imgSize.width, size / imgSize.height)
            let drawW = imgSize.width * scale
            let drawH = imgSize.height * scale
            let drawX = (size - drawW) * 0.5
            let drawY = drawH > size ? (size - drawH) * 0.25 : (size - drawH) * 0.5
            image.draw(in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
        }
    }

    private func captureCurrentVideoFrame() -> UIImage? {
        guard let output = videoOutput else { return nil }
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        guard itemTime.isValid, output.hasNewPixelBuffer(forItemTime: itemTime),
              let pb = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) else {
            return nil
        }
        let ciImage = CIImage(cvPixelBuffer: pb)
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = min(1.0, 320.0 / extent.width)
        let scaledCI = scale < 1.0 ? ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ciImage
        guard let cgImg = liveFrameCIContext.createCGImage(scaledCI, from: scaledCI.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImg)
    }

    private func updateNowPlayingInfo(syncActivity: Bool = false) {
        let epTitle = currentEpisode?.name ?? "ManiFlix"
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: movie.name,
            MPMediaItemPropertyArtist: epTitle,
            MPMediaItemPropertyAlbumTitle: epTitle,
            MPMediaItemPropertyMediaType: MPMediaType.movie.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
        if let img = fillArtworkImage ?? artworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if syncActivity {
            LiveActivityManager.shared.startOrUpdate(
                movieSlug: movie.slug,
                movieTitle: movie.name,
                episodeName: epTitle,
                currentTime: currentTime,
                duration: duration,
                isPlaying: isPlaying,
                liveFrameImage: latestLiveFrameImage,
                posterImage: artworkImage ?? fillArtworkImage
            )
        }
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
            if currentTime > 5 && duration > 10 {
                let epName = currentEpisode?.name ?? "Tập \(episodeIndex + 1)"
                let cur = currentTime
                let dur = duration
                Task {
                    await AppState.shared.recordProgress(
                        movie: movie,
                        episodeIndex: episodeIndex,
                        episodeName: epName,
                        currentTime: cur,
                        duration: dur,
                        forceWidgetSync: true
                    )
                }
            } else {
                WidgetSyncBridge.shared.syncFromCurrentState(force: true)
            }
        } else {
            player.play()
            player.rate = playbackRate
            isPlaying = true
        }
        updateNowPlayingInfo(syncActivity: true)
        Haptics.impact(.light)
    }

    func seek(to seconds: Double, programmatic: Bool = false) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.35, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: tolerance, toleranceAfter: tolerance)
        currentTime = clamped
        if !programmatic {
            for marker in filteredTimelineMarkers {
                let mode = marker.mode ?? (marker.type == "ad" ? "cut" : (marker.type == "credit" ? "mark" : "skip"))
                let endSec = effectiveEnd(for: marker)
                if mode == "skip" && clamped >= marker.start && clamped < endSec {
                    skippedCutIds.remove(marker.id)
                    dismissedSkipIds.remove(marker.id)
                }
            }
            evaluateAdAndIntroMarkers(at: clamped)
        }
        updateNowPlayingInfo(syncActivity: true)
    }

    func seekRelative(_ delta: Double) {
        seek(to: currentTime + delta)
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
        updateNowPlayingInfo(syncActivity: true)
        showToast("Tốc độ \(String(format: "%.2g", rate))x")
    }

    func skipActiveMarker() {
        guard let marker = activeSkipPrompt else { return }
        let endSec = effectiveEnd(for: marker)
        skippedCutIds.insert(marker.id)
        activeSkipPrompt = nil
        recordUndoAnchor(previousTime: currentTime)
        seek(to: endSec + 0.1, programmatic: true)
        Haptics.impact(.medium)
    }

    func dismissSkipPrompt() {
        if let marker = activeSkipPrompt {
            dismissedSkipIds.insert(marker.id)
        }
        activeSkipPrompt = nil
    }

    func handleOutroAction() {
        guard let marker = activeOutroPrompt else { return }
        dismissedSkipIds.insert(marker.id)
        activeOutroPrompt = nil
        if hasNextEpisode {
            nextEpisode()
        } else {
            let endSec = effectiveEnd(for: marker)
            recordUndoAnchor(previousTime: currentTime)
            seek(to: min(endSec + 0.1, max(0, duration - 1)))
        }
        Haptics.impact(.medium)
    }

    func dismissOutroPrompt() {
        if let marker = activeOutroPrompt {
            dismissedSkipIds.insert(marker.id)
        }
        activeOutroPrompt = nil
    }

    func selectEpisode(serverIdx: Int, epIdx: Int) {
        serverIndex = serverIdx
        episodeIndex = epIdx
        pendingResumeSeconds = AppState.shared.savedResumeTime(slug: movie.slug, episodeIndex: epIdx)
        loadCurrentEpisode(resetFailover: true)
    }

    func selectServer(_ idx: Int) {
        guard let srv = servers[safe: idx], !srv.server_data.isEmpty else { return }
        let targetEpIdx = min(max(0, episodeIndex), srv.server_data.count - 1)
        selectEpisode(serverIdx: idx, epIdx: targetEpIdx)
    }

    func previousEpisode() {
        guard hasPreviousEpisode else { return }
        selectEpisode(serverIdx: serverIndex, epIdx: episodeIndex - 1)
    }

    func nextEpisode() {
        guard hasNextEpisode else { return }
        selectEpisode(serverIdx: serverIndex, epIdx: episodeIndex + 1)
    }

    func refreshSpatialAudio() {
        AudioSpatialEngine.shared.configureAudioSession()
        if let item = player.currentItem {
            AudioSpatialEngine.shared.applySettings(to: item, player: player)
        }
        showToast(AudioSpatialEngine.shared.activeSpatialSummary)
    }

    func refreshVolumeBoost() {
        if let item = player.currentItem {
            AudioSpatialEngine.shared.applyVolumeBoost(to: item, player: player)
        }
    }

    func showToast(_ text: String) {
        statusToast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if self.statusToast == text {
                self.statusToast = nil
            }
        }
    }

    func shutdown() {
        for (command, target) in remoteBindings { command.removeTarget(target) }
        remoteBindings.removeAll()
        let epName = currentEpisode?.name ?? "Tập \(episodeIndex + 1)"
        let cur = currentTime
        let dur = duration
        if cur > 5 && dur > 10 {
            Task {
                await AppState.shared.recordProgress(
                    movie: movie,
                    episodeIndex: episodeIndex,
                    episodeName: epName,
                    currentTime: cur,
                    duration: dur,
                    forceWidgetSync: true
                )
            }
        }
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        player.pause()
        cleanupObservers()
        pipPossibleObserver?.invalidate()
        pipPossibleObserver = nil
        subtitleClock.attach(nil)
        player.replaceCurrentItem(with: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        LiveActivityManager.shared.endAll()
    }

    private func cleanupObservers() {
        stallTimer?.cancel()
        videoOutput = nil
        if let obs = timeObserver {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusObserver?.invalidate()
        statusObserver = nil
        bufferObserver?.invalidate()
        bufferObserver = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
            endObserver = nil
        }
    }

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

extension PlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
            if !AppState.shared.isPlayerPresented && !self.isPlaying {
                AppState.shared.stopPlaybackCompletely()
            }
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            AppState.shared.isPlayerPresented = true
            completionHandler(true)
        }
    }
}
