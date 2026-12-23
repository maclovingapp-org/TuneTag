import AVFoundation
import TuneTagCore

/// Plays a file so people can check what they're tagging. Uses macOS's own decoders.
@Observable
final class AudioPlayer: NSObject {
    private(set) var item: AudioItem?
    private(set) var isPlaying = false
    var position: Double = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    var duration: Double { player?.duration ?? 0 }

    /// Returns false when macOS can't play the format.
    func toggle(_ item: AudioItem) -> Bool {
        if self.item?.id == item.id, let player {
            if player.isPlaying { player.pause(); isPlaying = false; ticker?.cancel() } else { player.play(); isPlaying = true; tick() }
            return true
        }
        stop()
        guard let new = try? AVAudioPlayer(contentsOf: item.url), new.play() else { return false }
        player = new
        self.item = item
        isPlaying = true
        tick()
        return true
    }

    func seek(to time: Double) {
        player?.currentTime = time
        position = time
    }

    func stop() {
        ticker?.cancel()
        player?.stop()
        player = nil
        item = nil
        isPlaying = false
        position = 0
    }

    private func tick() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, let player = self.player, !Task.isCancelled else { return }
                self.position = player.currentTime
                if !player.isPlaying { self.stop(); return }
            }
        }
    }
}
