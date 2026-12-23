import MediaPlayer
import UIKit

/// Lock Screen, Control Center, headphone and media-key controls for the MPV player. AVKit playback
/// publishes its own. On Apple TV this is also what puts the player on a nearby iPhone's Lock Screen.
@MainActor
final class NowPlayingControls {
    static let shared = NowPlayingControls()

    private weak var player: PlayerModel?
    private var updates: Task<Void, Never>?
    private var artwork: MPMediaItemArtwork?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var lastPlayPause: (fromSiriRemote: Bool, at: Date)?

    /// On Apple TV one press of the Siri Remote reaches both the player's controls and these commands,
    /// so whichever hears it second stands down. Repeated presses from one place all count.
    func acceptPlayPause(fromSiriRemote: Bool) -> Bool {
        let now = Date()
        if let last = lastPlayPause, last.fromSiriRemote != fromSiriRemote, now.timeIntervalSince(last.at) < 0.6 {
            return false
        }
        lastPlayPause = (fromSiriRemote, now)
        return true
    }

    func attach(_ player: PlayerModel, artworkURL: URL?) {
        clear()
        self.player = player
        addCommands()
        updates = Task { [weak self] in
            while !Task.isCancelled {
                self?.publish()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        guard let artworkURL else { return }
        Task { [weak self, weak player] in
            var request = URLRequest(url: artworkURL)
            AccessGateway.apply(&request)
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let image = UIImage(data: data),
                  let self, let player, self.player === player else { return }
            artwork = Self.artwork(from: image)
            publish()
        }
    }

    /// Ignored unless `player` is the one being shown, so a finished episode can't clear the next one.
    func detach(_ player: PlayerModel) {
        guard self.player === player else { return }
        clear()
    }

    private func clear() {
        updates?.cancel()
        updates = nil
        artwork = nil
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        if player != nil {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
        }
        player = nil
    }

    private func publish() {
        guard let player else { return }
        let item = player.plan.item
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPaused ? 0 : Double(player.playbackRate),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(player.playbackRate),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        if let show = item.seriesName { info[MPMediaItemPropertyArtist] = show }
        if player.plan.isLive == true {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        } else if player.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = player.duration
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        // The Mac goes by this rather than by the playback rate.
        MPNowPlayingInfoCenter.default().playbackState = player.isPaused ? .paused : .playing
    }

    private func addCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: PlaybackPreferences.skipForward)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: PlaybackPreferences.skipBackward)]
        add(center.playCommand) { [weak self] player, _ in
            if player.isPaused, self?.acceptPlayPause(fromSiriRemote: false) == true { player.togglePlayPause() }
        }
        add(center.pauseCommand) { [weak self] player, _ in
            if !player.isPaused, self?.acceptPlayPause(fromSiriRemote: false) == true { player.togglePlayPause() }
        }
        add(center.togglePlayPauseCommand) { [weak self] player, _ in
            if self?.acceptPlayPause(fromSiriRemote: false) == true { player.togglePlayPause() }
        }
        add(center.skipForwardCommand) { player, _ in player.skip(by: PlaybackPreferences.skipForward) }
        add(center.skipBackwardCommand) { player, _ in player.skip(by: -PlaybackPreferences.skipBackward) }
        add(center.changePlaybackPositionCommand) { player, position in
            if let position { player.seek(to: position) }
        }
    }

    private func add(
        _ command: MPRemoteCommand,
        _ action: @escaping @MainActor @Sendable (PlayerModel, TimeInterval?) -> Void
    ) {
        command.isEnabled = true
        // MediaPlayer may call from any queue.
        let target = command.addTarget { @Sendable [weak self] event in
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            Task { @MainActor in
                guard let self, let player = self.player else { return }
                action(player, position)
                self.publish()
            }
            return .success
        }
        targets.append((command, target))
    }

    /// MediaPlayer asks for the image off the main thread, so the closure must not inherit this actor.
    private nonisolated static func artwork(from image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
