import AVFoundation
import MediaPlayer
import UIKit

/// Scope command targets to the visible Music session. Leave existing movie targets intact.
@MainActor
final class MusicRemote {
    private var bindings: [(MPRemoteCommand, Any?, Bool)] = []
    private var art: MPMediaItemArtwork?
    private var imageTask: Task<Void, Never>?
    private var owner: String?
    private let commands = MPRemoteCommandCenter.shared()

    func prepare(_ session: MusicSession, track: AudiusTrack) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playback, mode: .default, options: [])
        try audio.setActive(true)
        if bindings.isEmpty {
            bind(commands.playCommand) { [weak session] _ in
                if let session, !session.playing && !session.waiting { session.toggle() }
            }
            bind(commands.pauseCommand) { [weak session] _ in
                if let session, session.playing || session.waiting { session.toggle() }
            }
            bind(commands.togglePlayPauseCommand) { [weak session] _ in session?.toggle() }
            bind(commands.previousTrackCommand) { [weak session] _ in session?.step(-1) }
            bind(commands.nextTrackCommand) { [weak session] _ in session?.step(1) }
            bind(commands.changePlaybackPositionCommand) { [weak session] event in
                if let event = event as? MPChangePlaybackPositionCommandEvent {
                    session?.seek(to: event.positionTime)
                }
            }
            for command in [commands.skipForwardCommand, commands.skipBackwardCommand] {
                bindings.append((command, nil, command.isEnabled))
                command.isEnabled = false
            }
        }
        owner = "audius:" + track.id
        art = nil
        imageTask?.cancel()
        if let url = track.cover {
            imageTask = Task { [weak self, weak session] in
                guard let data = try? await AudiusCatalog.artwork(url),
                      !Task.isCancelled, let image = UIImage(data: data),
                      let self, let session, session.current?.id == track.id else { return }
                self.art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.update(session)
            }
        }
        update(session)
    }

    private func bind(_ command: MPRemoteCommand, action: @escaping @MainActor (MPRemoteCommandEvent) -> Void) {
        let previous = command.isEnabled
        command.isEnabled = true
        let token = command.addTarget { event in
            Task { @MainActor in action(event) }
            return .success
        }
        bindings.append((command, token, previous))
    }

    func update(_ session: MusicSession) {
        guard let track = session.current, let owner, owner == "audius:" + track.id else { return }
        commands.nextTrackCommand.isEnabled = session.canAdvance
        commands.previousTrackCommand.isEnabled = session.canGoBack
        commands.changePlaybackPositionCommand.isEnabled = session.duration > 0 && !session.failed
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyExternalContentIdentifier: owner,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: session.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: session.playing ? 1.0 : 0.0
        ]
        if session.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = session.duration }
        if let art { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func close() {
        imageTask?.cancel()
        imageTask = nil
        art = nil
        guard !bindings.isEmpty else { return }
        let center = MPNowPlayingInfoCenter.default()
        let identifier = center.nowPlayingInfo?[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String
        let ownsAudio = center.nowPlayingInfo == nil || identifier == owner
        for (command, token, previous) in bindings {
            if let token { command.removeTarget(token) }
            if ownsAudio { command.isEnabled = previous }
        }
        bindings.removeAll()
        owner = nil
        if ownsAudio {
            center.nowPlayingInfo = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
