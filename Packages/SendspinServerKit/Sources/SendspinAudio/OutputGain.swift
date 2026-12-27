import Foundation

/// The level `LocalPlayer` gives the audio: its mute, and its volume on outputs that have none
/// of their own to set. At full volume the samples stay as they are.
///
/// Below that they keep their resolution: they're scaled as 32-bit float, and dithered for the
/// output's bit depth, so what's below its steps stays there under a constant faint noise and
/// isn't rounded away into distortion.
///
/// Render thread only; allocates nothing.
struct OutputGain {
    private var gain: Float = 1
    /// Nil before the first audio, which starts at its level.
    private var target: Float?
    private var step: Float = 0
    private var rampLeft = 0
    private let rampFrames: Int
    private var randomState: UInt32 = 0x9E37_79B9

    init(sampleRate: Int) {
        rampFrames = max(1, sampleRate / 100)
    }

    /// Volumes are perceived loudness (player/v1.md): 50 is half as loud as 100.
    static func amplitude(volume: Int) -> Float {
        Float(pow(Double(max(0, min(100, volume))) / 100, 1.5))
    }

    /// Bring interleaved stereo frames to `target`, over 10 ms when it's a new one. `bitDepth` is
    /// what the output rounds them to; nil when that's no coarser than float.
    mutating func apply(to samples: UnsafeMutablePointer<Float>, frames: Int, target: Float, bitDepth: Int?) {
        if self.target == nil { gain = target }
        if target != self.target ?? target {
            rampLeft = rampFrames
            step = (target - gain) / Float(rampFrames)
        }
        self.target = target
        guard gain != 1 || rampLeft > 0 else { return }
        let ditherStep = bitDepth.map { 1 / Float(1 << ($0 - 1)) } ?? 0
        for frame in 0..<frames {
            if rampLeft > 0 {
                rampLeft -= 1
                gain = rampLeft == 0 ? target : gain + step
            }
            for index in 2 * frame...2 * frame + 1 {
                let scaled = samples[index] * gain
                // Digital silence stays that.
                samples[index] = scaled == 0 || ditherStep == 0 ? scaled : scaled + ditherStep * triangularNoise()
            }
        }
    }

    /// −1…1, most often near 0: the noise that makes the rounding error independent of the audio.
    private mutating func triangularNoise() -> Float {
        uniformNoise() - uniformNoise()
    }

    /// 0..<1, by xorshift: the system's generator is too slow for the render thread.
    private mutating func uniformNoise() -> Float {
        randomState ^= randomState << 13
        randomState ^= randomState >> 17
        randomState ^= randomState << 5
        return Float(randomState >> 8) / Float(1 << 24)
    }
}
