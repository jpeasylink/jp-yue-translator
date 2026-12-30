import AVFoundation

// MARK: 慢速播放 (build 79). AVSpeechUtterance.rate hardly slows Apple's Japanese voice: 0.3 against 0.5 makes a sentence
// of 4.4 s last 5.3 s, and it differs from voice to voice. So the sentence is made at the normal speed and the finished
// sound is played slower; AVAudioPlayer keeps the pitch.

final class SlowSpeech {
    /// of the normal speed
    static let speed: Float = 0.6

    private let synth = AVSpeechSynthesizer()
    private var turn = 0

    func cancel() { turn += 1; synth.stopSpeaking(at: .immediate) }

    /// done (main thread): the sound at the normal speed, or nil if the voice gave none. Not called after cancel().
    func make(_ text: String, voice: AVSpeechSynthesisVoice?, rate: Float, done: @escaping (URL?) -> Void) {
        cancel()
        let mine = turn
        var over = false
        let end: (URL?) -> Void = { url in
            guard !over, mine == self.turn else { return }
            over = true
            done(url)
        }
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = rate
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slow.caf")
        var file: AVAudioFile?
        synth.write(u) { b in
            DispatchQueue.main.async {
                guard !over, mine == self.turn, let b = b as? AVAudioPCMBuffer else { return }
                // an empty buffer marks the end; letting go of the file closes it
                if b.frameLength <= 1 { let ok = file != nil; file = nil; end(ok ? url : nil); return }
                do {
                    if file == nil {
                        file = try AVAudioFile(forWriting: url, settings: b.format.settings, commonFormat: b.format.commonFormat, interleaved: b.format.isInterleaved)
                    }
                    try file?.write(from: b)
                } catch { file = nil; end(nil) }
            }
        }
        // never leave the button dead
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { end(nil) }
    }
}
