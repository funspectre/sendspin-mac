import AppKit
import MediaPlayer
import SendspinServerKit

/// What a server plays on this Mac, in macOS's Now Playing (Control Center, the lock screen),
/// and the media keys back to the server. While it isn't shown, the keys are other apps'.
@MainActor
final class NowPlayingCenter {
    private let control: @MainActor (NowPlaying.Command, Int?) -> Void
    private var status = SourceStatus()
    private var isShown = false
    /// Made once per image: macOS asks for it again on every update.
    private var artwork: (data: Data, item: MPMediaItemArtwork)?

    /// `control` sends a command to the server, with the position in ms to seek to.
    init(control: @escaping @MainActor (NowPlaying.Command, Int?) -> Void) {
        self.control = control
        let center = MPRemoteCommandCenter.shared()
        Self.handle(center.playCommand) { [weak self] _ in self?.send(.play) }
        Self.handle(center.pauseCommand) { [weak self] _ in self?.send(.pause) }
        Self.handle(center.togglePlayPauseCommand) { [weak self] _ in
            guard let self else { return }
            send(self.status.nowPlayingIsRunning ? .pause : .play)
        }
        Self.handle(center.nextTrackCommand) { [weak self] _ in self?.send(.next) }
        Self.handle(center.previousTrackCommand) { [weak self] _ in self?.send(.previous) }
        Self.handle(center.changePlaybackPositionCommand) { [weak self] position in
            guard let position else { return }
            self?.send(.seek, positionMs: Int(position * 1_000))
        }
        enableCommands([])
    }

    func update(_ status: SourceStatus) {
        let shows = status.showsNowPlaying(shown: isShown)
        guard shows || isShown else { return }
        let changed = shows != isShown || status.nowPlaying != self.status.nowPlaying
            || status.nowPlayingIsRunning != self.status.nowPlayingIsRunning
        self.status = status
        guard changed else { return }
        isShown = shows
        let center = MPNowPlayingInfoCenter.default()
        guard shows, let nowPlaying = status.nowPlaying else {
            artwork = nil
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            enableCommands([])
            return
        }
        center.nowPlayingInfo = info(nowPlaying, isRunning: status.nowPlayingIsRunning)
        center.playbackState = status.nowPlayingIsRunning ? .playing : .paused
        enableCommands(nowPlaying.commands)
    }

    private func send(_ command: NowPlaying.Command, positionMs: Int? = nil) {
        guard isShown else { return }
        control(command, positionMs)
    }

    private func info(_ nowPlaying: NowPlaying, isRunning: Bool) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlaying.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: isRunning ? nowPlaying.speed : 0,
            MPNowPlayingInfoPropertyIsLiveStream: nowPlaying.durationMs == nil,
        ]
        info[MPMediaItemPropertyArtist] = nowPlaying.artist
        info[MPMediaItemPropertyAlbumTitle] = nowPlaying.album
        info[MPMediaItemPropertyPlaybackDuration] = nowPlaying.durationMs.map { Double($0) / 1_000 }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] =
            nowPlaying.positionMs(atUs: ServerClock.nowMicros()).map { Double($0) / 1_000 }
        if nowPlaying.artwork != artwork?.data {
            artwork = nowPlaying.artwork.flatMap { data in Self.artworkItem(data).map { (data, $0) } }
        }
        info[MPMediaItemPropertyArtwork] = artwork?.item
        return info
    }

    private func enableCommands(_ commands: Set<NowPlaying.Command>) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = commands.contains(.play)
        center.pauseCommand.isEnabled = commands.contains(.pause)
        center.togglePlayPauseCommand.isEnabled = commands.contains(.play) || commands.contains(.pause)
        center.nextTrackCommand.isEnabled = commands.contains(.next)
        center.previousTrackCommand.isEnabled = commands.contains(.previous)
        center.changePlaybackPositionCommand.isEnabled = commands.contains(.seek)
    }

    // MediaPlayer calls these closures on threads of its own, so they mustn't be the main actor's.

    private nonisolated static func handle(_ command: MPRemoteCommand,
                                           _ action: @escaping @MainActor @Sendable (TimeInterval?) -> Void) {
        command.addTarget { event in
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            Task { @MainActor in action(position) }
            return .success
        }
    }

    private nonisolated static func artworkItem(_ data: Data) -> MPMediaItemArtwork? {
        guard let size = NSImage(data: data)?.size, size.width > 0 else { return nil }
        return MPMediaItemArtwork(boundsSize: size) { _ in NSImage(data: data) ?? NSImage() }
    }
}
