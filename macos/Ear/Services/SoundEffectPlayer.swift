import AVFoundation
import Foundation

/// Synthesizes the crisp crystal "ding" chime matching `desktop/ui/sound.ts`
/// (C6 1046.5Hz -> 1052Hz + C7 2093Hz overtone, 0.65s exponential decay).
@MainActor
public final class SoundEffectPlayer {
    public static let shared = SoundEffectPlayer()

    private var player: AVAudioPlayer?
    private lazy var dingWAVData: Data = Self.synthesizeDingWAV()

    private init() {}

    public func playDing() {
        // Skip audio hardware access during unit tests.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        do {
            let audioPlayer = try AVAudioPlayer(data: dingWAVData)
            audioPlayer.prepareToPlay()
            audioPlayer.play()
            self.player = audioPlayer
        } catch {
            // Graceful fallback when audio output is unavailable.
        }
    }

    /// Generates an in-memory 16-bit mono PCM WAV buffer matching `desktop/ui/sound.ts`.
    nonisolated static func synthesizeDingWAV(sampleRate: Double = 44_100, duration: Double = 0.65) -> Data {
        let frameCount = Int(sampleRate * duration)
        var samples = [Int16](repeating: 0, count: frameCount)
        var phase1 = 0.0
        var phase2 = 0.0

        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            // Master envelope: 8ms linear attack + exponential decay to 0.0001 at 0.65s
            let masterEnv: Double
            if t < 0.008 {
                masterEnv = 0.28 * (t / 0.008)
            } else {
                let frac = (t - 0.008) / (duration - 0.008)
                masterEnv = 0.28 * pow(0.0001 / 0.28, frac)
            }

            // Primary tone: C6 1046.5Hz -> 1052Hz over 0.08s
            let f1: Double
            if t < 0.08 {
                f1 = 1046.5 * pow(1052.0 / 1046.5, t / 0.08)
            } else {
                f1 = 1052.0
            }
            phase1 += 2.0 * .pi * f1 / sampleRate

            // Harmonic overtone: C7 2093Hz with 0.35s exponential decay
            phase2 += 2.0 * .pi * 2093.0 / sampleRate
            let env2: Double = t < 0.35 ? 0.35 * pow(0.0001 / 0.35, t / 0.35) : 0.0

            let sample = (sin(phase1) + sin(phase2) * env2) * masterEnv
            let clamped = max(-1.0, min(1.0, sample))
            samples[i] = Int16(clamped * Double(Int16.max))
        }

        let dataSize = UInt32(frameCount * 2)
        let chunkSize = 36 + dataSize
        var data = Data(capacity: Int(44 + dataSize))
        data.append("RIFF".data(using: .ascii)!)
        var cs = chunkSize.littleEndian
        data.append(Data(bytes: &cs, count: 4))
        data.append("WAVEfmt ".data(using: .ascii)!)
        var subchunk1 = UInt32(16).littleEndian
        var audioFormat = UInt16(1).littleEndian
        var channels = UInt16(1).littleEndian
        var sr = UInt32(sampleRate).littleEndian
        var byteRate = (UInt32(sampleRate) * 2).littleEndian
        var blockAlign = UInt16(2).littleEndian
        var bitsPerSample = UInt16(16).littleEndian
        data.append(Data(bytes: &subchunk1, count: 4))
        data.append(Data(bytes: &audioFormat, count: 2))
        data.append(Data(bytes: &channels, count: 2))
        data.append(Data(bytes: &sr, count: 4))
        data.append(Data(bytes: &byteRate, count: 4))
        data.append(Data(bytes: &blockAlign, count: 2))
        data.append(Data(bytes: &bitsPerSample, count: 2))
        data.append("data".data(using: .ascii)!)
        var ds = dataSize.littleEndian
        data.append(Data(bytes: &ds, count: 4))
        samples.withUnsafeBufferPointer { ptr in
            data.append(UnsafeBufferPointer(start: UnsafeRawPointer(ptr.baseAddress)?.assumingMemoryBound(to: UInt8.self), count: Int(dataSize)))
        }
        return data
    }
}
