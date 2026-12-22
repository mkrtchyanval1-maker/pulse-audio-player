import AVFAudio
import Foundation

/// A short, gently faded mono chime. Generate the tiny PCM WAV once, entirely in memory.
@MainActor
final class ConfirmationTone {
    private var player: AVAudioPlayer?
    private static let wav = makeWAV()

    func play(suppress: (TimeInterval) -> Void) {
        if player == nil { player = try? AVAudioPlayer(data: Self.wav) }
        guard let player else { return }
        player.currentTime = 0
        player.volume = 0.16
        guard player.prepareToPlay() else { return }
        suppress(player.duration + 0.2)
        player.play()
    }

    func reset() {
        player?.stop()
        player = nil
    }

    private static func makeWAV() -> Data {
        let rate = 24_000
        let frames = rate * 7 / 100
        var data = Data()
        func tag(_ name: String) { data.append(contentsOf: name.utf8) }
        func write<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) }
        }
        tag("RIFF")
        write(UInt32(36 + frames * 2))
        tag("WAVEfmt ")
        write(UInt32(16))
        write(UInt16(1))
        write(UInt16(1))
        write(UInt32(rate))
        write(UInt32(rate * 2))
        write(UInt16(2))
        write(UInt16(16))
        tag("data")
        write(UInt32(frames * 2))
        for i in 0..<frames {
            let t = Double(i) / Double(rate)
            let envelope = sin(Double.pi * Double(i) / Double(frames))
            write(Int16(28_000 * envelope * envelope * sin(2 * Double.pi * 880 * t)))
        }
        return data
    }
}
