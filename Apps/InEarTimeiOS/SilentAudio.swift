import AVFoundation
import EarCore
import Foundation

/// Keeps the app running in the background by playing silence on a loop.
///
/// iOS only keeps an app with `UIBackgroundModes = audio` alive while it is
/// genuinely playing something, so activating the session is not enough on its
/// own. The category is `.playback` with `.mixWithOthers` and the volume is
/// zero, which is what lets music, reels and YouTube carry on untouched.
@MainActor
final class SilentAudio {
    private var player: AVAudioPlayer?

    var isPlaying: Bool { player?.isPlaying ?? false }

    func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: try Self.silentFileURL())
            player.numberOfLoops = -1
            player.volume = 0
            player.play()
            self.player = player
            EarLog.tracker.info("silent keep-alive playing")
        } catch {
            EarLog.tracker.error("silent keep-alive failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        player?.stop()
        player = nil
    }

    /// One second of 16-bit mono silence, written to a temporary file once.
    /// Generated rather than shipped as an asset so there is no binary blob in
    /// the repository for something this trivial.
    private static func silentFileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("silence.wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }

        let sampleRate = 44_100
        let dataBytes = sampleRate * 2      // one second, 16-bit, mono
        var wav = Data()
        func text(_ s: String) { wav.append(contentsOf: s.utf8) }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }

        text("RIFF");  u32(UInt32(36 + dataBytes));  text("WAVE")
        text("fmt ");  u32(16)                       // PCM header length
        u16(1); u16(1)                               // PCM, mono
        u32(UInt32(sampleRate))
        u32(UInt32(sampleRate * 2))                  // bytes per second
        u16(2); u16(16)                              // block align, bits per sample
        text("data"); u32(UInt32(dataBytes))
        wav.append(Data(count: dataBytes))           // the silence itself

        try wav.write(to: url)
        return url
    }
}
