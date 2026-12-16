import AVFoundation
import Combine
import Foundation

@MainActor
final class MusicSession: ObservableObject {
    @Published private(set) var queue: [AudiusTrack] = []
    @Published private(set) var favorites: [AudiusTrack] = []
    @Published private(set) var current: AudiusTrack?
    @Published private(set) var playing = false
    @Published private(set) var waiting = false
    @Published private(set) var failed = false
    @Published private(set) var elapsed = 0.0
    @Published private(set) var duration = 0.0

    private let player = AVPlayer()
    private let remote = MusicRemote()
    private var observers = Set<AnyCancellable>()
    private var clock: Any?
    private var finished = false

    private var index: Int? { queue.firstIndex { $0.id == current?.id } }
    var canGoBack: Bool { (index ?? 0) > 0 }
    var canAdvance: Bool { index.map { $0 + 1 < queue.count } ?? false }

    func favorite(_ track: AudiusTrack) {
        if let i = favorites.firstIndex(where: { $0.id == track.id }) {
            favorites.remove(at: i)
        } else {
            favorites.insert(track, at: 0)
        }
    }

    func enqueue(_ track: AudiusTrack) {
        guard !queue.contains(where: { $0.id == track.id }) else { return }
        queue.append(track)
        pushNowPlaying()
    }

    func remove(_ track: AudiusTrack) {
        guard current?.id != track.id else { return }
        queue.removeAll { $0.id == track.id }
        pushNowPlaying()
    }

    func select(_ track: AudiusTrack, from tracks: [AudiusTrack]) {
        if current?.id == track.id {
            toggle()
            return
        }
        // Preserve a manually assembled queue. Otherwise start a queue from the visible list.
        if !queue.contains(where: { $0.id == track.id }) { queue = tracks }
        start(track)
    }

    func step(_ delta: Int) {
        guard let i = index, queue.indices.contains(i + delta) else { return }
        start(queue[i + delta])
    }

    func pause() { player.pause() }

    func toggle() {
        guard let track = current else { return }
        if failed || finished {
            start(track)
        } else if player.timeControlStatus == .paused {
            player.play()
        } else {
            player.pause()
        }
    }

    func seek(to seconds: Double) {
        guard duration > 0, !failed, seconds.isFinite else { return }
        finished = false
        elapsed = max(0, min(seconds, duration))
        player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
        pushNowPlaying()
    }

    func pushNowPlaying() { remote.update(self) }

    private func start(_ track: AudiusTrack) {
        clearPlayer()
        current = track
        do { try remote.prepare(self, track: track) }
        catch {
            remote.close()
            markFailed()
            return
        }
        let item = AVPlayerItem(url: track.stream)
        player.replaceCurrentItem(with: item)
        waiting = true

        item.publisher(for: \.status, options: [.initial, .new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                guard let self, let item, self.player.currentItem === item else { return }
                if status == .failed { self.markFailed() }
                if status == .readyToPlay { self.updateTime(item) }
            }
            .store(in: &observers)

        player.publisher(for: \.timeControlStatus, options: [.new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] state in
                guard let self, let item, self.player.currentItem === item, !self.failed else { return }
                self.waiting = state == .waitingToPlayAtSpecifiedRate
                self.playing = state == .playing
                self.pushNowPlaying()
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                guard let self, let item, self.player.currentItem === item else { return }
                self.markFailed()
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                guard let self, let item, self.player.currentItem === item else { return }
                if self.canAdvance { self.step(1) }
                else {
                    self.finished = true
                    self.playing = false
                    self.waiting = false
                    self.pushNowPlaying()
                    MusicLiveLyrics.shared.end()
                }
            }
            .store(in: &observers)

        clock = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
        ) { [weak self, weak item] _ in
            Task { @MainActor in
                guard let self, let item, self.player.currentItem === item else { return }
                self.updateTime(item)
            }
        }
        player.play()
    }

    private func updateTime(_ item: AVPlayerItem) {
        let length = item.duration.seconds
        let position = item.currentTime().seconds
        if length.isFinite && length > 0 && duration != length {
            duration = length
            pushNowPlaying()
        }
        if position.isFinite { elapsed = max(0, position) }
    }

    private func markFailed() {
        player.pause()
        playing = false
        waiting = false
        failed = true
        pushNowPlaying()
        MusicLiveLyrics.shared.end()
    }

    private func clearPlayer() {
        MusicLiveLyrics.shared.end()
        observers.removeAll()
        if let clock { player.removeTimeObserver(clock) }
        clock = nil
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        player.replaceCurrentItem(with: nil)
        playing = false
        waiting = false
        failed = false
        finished = false
        elapsed = 0
        duration = 0
    }

    func close() {
        clearPlayer()
        remote.close()
        current = nil
        queue = []
        favorites = []
    }

    deinit {
        if let clock { player.removeTimeObserver(clock) }
    }
}
