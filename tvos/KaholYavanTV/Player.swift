import AVFoundation
import MediaPlayer
import SwiftUI

/// One player for the live stream and for archive episodes, with the remote's play/pause and the system "Now Playing".
@MainActor
final class Player: ObservableObject {
    static let shared = Player()

    enum Item: Equatable { case live, episode(Episode) }

    @Published private(set) var item: Item?
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0

    var stream = fallbackStream
    private let player = AVPlayer()
    private var observers: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var liveTitle = "רדיו כחול יוון"
    private var liveArtist = "שידור חי"

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        observers.append(player.observe(\.timeControlStatus) { [weak self] p, _ in
            Task { @MainActor in
                self?.playing = p.timeControlStatus == .playing
                self?.loading = p.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self?.publishNowPlaying()
            }
        })
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.position = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite { self.duration = d }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            // After a call or another app's sound, play on if we were playing.
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            Task { @MainActor in if self?.item != nil { self?.resume() } }
        }
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(30) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-15) }; return .success }
    }

    func playLive() {
        guard let url = URL(string: stream) else { return }
        start(.live, url: url)
    }

    func play(_ e: Episode) {
        if item == .episode(e) { toggle(); return }
        guard let url = URL(string: e.audio) else { return }
        start(.episode(e), url: url)
    }

    func toggle() { playing || loading ? pause() : resume() }

    func pause() {
        // Live radio has nothing to come back to: stop it, so play starts from now.
        if item == .live { player.replaceCurrentItem(with: nil) }
        player.pause()
    }

    func resume() {
        switch item {
        case .live: playLive()
        case .episode: try? AVAudioSession.sharedInstance().setActive(true); player.play()
        case nil: playLive()
        }
    }

    func skip(_ by: Double) {
        guard case .episode = item else { return }
        let to = max(0, min(position + by, duration > 0 ? duration - 1 : position + by))
        player.seek(to: CMTime(seconds: to, preferredTimescale: 1))
    }

    func isCurrent(_ e: Episode) -> Bool { item == .episode(e) }

    func updateLiveInfo(_ st: Studio) {
        if let n = st.now { liveTitle = n.title; liveArtist = n.artist.isEmpty ? "רדיו כחול יוון" : n.artist }
        if item == .live { publishNowPlaying() }
    }

    private func start(_ it: Item, url: URL) {
        item = it
        position = 0; duration = 0
        try? AVAudioSession.sharedInstance().setActive(true)
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.play()
        publishNowPlaying()
    }

    private func publishNowPlaying() {
        var info: [String: Any] = [:]
        switch item {
        case .live:
            info[MPMediaItemPropertyTitle] = liveTitle
            info[MPMediaItemPropertyArtist] = liveArtist
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        case .episode(let e):
            info[MPMediaItemPropertyTitle] = e.title
            info[MPMediaItemPropertyArtist] = e.label
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        case nil: break
        }
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
