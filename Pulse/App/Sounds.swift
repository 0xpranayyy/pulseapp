import AVFoundation

/// Pulse's sound effects. There is one so far: the receipt printer, made
/// for Pulse (see Supporting/sound/make_receipt_sound.py) and timed to the
/// receipt's feed animation step for step.
///
/// The session is `.ambient`: the phone's silent switch mutes it, and
/// it mixes with whatever is already playing instead of stopping it.
@MainActor
final class SoundEffect {
    private let player: AVAudioPlayer?

    init(named name: String, extension ext: String = "m4a", volume: Float = 0.8) {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext)
                ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Sounds"),
              let player = try? AVAudioPlayer(contentsOf: url) else {
            self.player = nil
            return
        }
        player.volume = volume
        self.player = player
    }

    /// Loads the audio ahead of time, so `play()` starts on the frame it
    /// is asked to rather than a beat later.
    func prepare() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player?.prepareToPlay()
    }

    func play(enabled: Bool) {
        guard enabled, let player else { return }
        try? AVAudioSession.sharedInstance().setActive(true, options: [])
        player.currentTime = 0
        player.play()
    }

    func stop() { player?.stop() }
}
