import AVFoundation

/// Pulse's sound effects. There is one so far: the receipt printer, made
/// for Pulse (see Supporting/sound/make_receipt_sound.py) and timed to the
/// receipt's feed animation step for step.
///
/// The session is `.ambient`: the phone's silent switch mutes it, and it
/// mixes with whatever is already playing instead of stopping it.
///
/// Everything touching audio runs on its own queue. Configuring or
/// activating the audio session can stall for seconds (a route change, a
/// busy audio server, a simulator without audio), and on the main thread
/// that froze the receipt mid-print.
final class SoundEffect: @unchecked Sendable {
    /// Loaded on first use and kept, so every later receipt plays at once.
    static let receiptPrinter = SoundEffect(named: "receipt-print")

    private let queue = DispatchQueue(label: "com.pulse.sound", qos: .userInitiated)
    private var player: AVAudioPlayer?

    init(named name: String, extension ext: String = "m4a", volume: Float = 0.8) {
        queue.async { [self] in
            guard let url = Bundle.main.url(forResource: name, withExtension: ext)
                    ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Sounds"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { return }
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            player.volume = volume
            player.prepareToPlay()
            self.player = player
        }
    }

    /// Starts from the top. Returns at once; the sound follows as soon as
    /// the audio system is ready.
    func play(enabled: Bool) {
        guard enabled else { return }
        queue.async { [self] in
            guard let player else { return }
            try? AVAudioSession.sharedInstance().setActive(true, options: [])
            player.currentTime = 0
            player.play()
        }
    }

    func stop() {
        queue.async { [self] in player?.stop() }
    }
}
