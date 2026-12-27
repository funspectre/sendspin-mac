import Foundation
import Testing
@testable import SendspinAudio

struct OutputGainTests {
    private static let rate = 48_000

    /// `value` on both channels, through `gain` in renders of `render` frames.
    private static func play(_ gain: inout OutputGain, _ values: [Float], to target: Float, bits: Int? = nil,
                             render: Int = 512) -> [Float] {
        var samples = values.flatMap { [$0, $0] }
        samples.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: values.count, by: render) {
                gain.apply(to: buffer.baseAddress! + 2 * start, frames: min(render, values.count - start),
                           target: target, bitDepth: bits)
            }
        }
        return samples
    }

    /// Playing at `target`.
    private static func settled(at target: Float) -> OutputGain {
        var gain = OutputGain(sampleRate: rate)
        _ = play(&gain, [0], to: target)
        return gain
    }

    private static func noise(_ count: Int) -> [Float] {
        var random = SystemRandomNumberGenerator()
        return (0..<count).map { _ in Float(Int16.random(in: .min ... .max, using: &random)) / 32_768 }
    }

    /// player/v1.md: `amplitude = (volume / 100)^1.5`.
    @Test func followsTheSpecsLoudnessCurve() {
        #expect(OutputGain.amplitude(volume: 100) == 1)
        #expect(OutputGain.amplitude(volume: 0) == 0)
        #expect(abs(OutputGain.amplitude(volume: 50) - 0.35355) < 0.0001)
        #expect(OutputGain.amplitude(volume: 130) == 1)
        #expect(OutputGain.amplitude(volume: -5) == 0)
    }

    @Test(arguments: [16, 24])
    func fullVolumeLeavesEverySampleAsItIs(bits: Int) {
        var gain = OutputGain(sampleRate: Self.rate)
        let values = Self.noise(4_800)
        #expect(Self.play(&gain, values, to: 1, bits: bits) == values.flatMap { [$0, $0] })
        // Also once it's back at full volume.
        _ = Self.play(&gain, values, to: 0.3, bits: bits)
        _ = Self.play(&gain, values, to: 1, bits: bits)
        #expect(Self.play(&gain, values, to: 1, bits: bits) == values.flatMap { [$0, $0] })
    }

    /// Every 16-bit sample can be read back from a 24-bit output at 6 %, a 37 dB cut.
    @Test func aQuietVolumeKeeps16BitsOnA24BitOutput() {
        let amplitude = OutputGain.amplitude(volume: 6)
        var gain = Self.settled(at: amplitude)
        let values = Self.noise(48_000)
        let output = Self.play(&gain, values, to: amplitude, bits: 24)
        let steps = Double(1 << 23)
        let lost = values.indices.filter { index in
            let heard = (Double(output[2 * index]) * steps).rounded() / steps
            return Int((heard / Double(amplitude) * 32_768).rounded()) != Int(values[index] * 32_768)
        }
        #expect(lost.isEmpty)
    }

    /// A level below the output's own steps is there on average, where rounding alone loses it.
    @Test func ditherKeepsWhatsBelowTheOutputsSteps() {
        let step = Float(1) / 32_768
        var gain = Self.settled(at: 0.3)
        let output = Self.play(&gain, [Float](repeating: step, count: 200_000), to: 0.3, bits: 16)
        let rounded = output.map { ($0 / step).rounded() }
        let mean = rounded.reduce(0, +) / Float(rounded.count)
        #expect(abs(mean - 0.3) < 0.02)
    }

    @Test func ditherIsOnlyForOutputsThatRound() {
        var gain = Self.settled(at: 0.5)
        let values = Self.noise(1_000)
        let halved = values.flatMap { [$0 * 0.5, $0 * 0.5] }
        #expect(Self.play(&gain, values, to: 0.5) == halved)
        #expect(Self.play(&gain, values, to: 0.5, bits: 24) != halved)
    }

    @Test func silenceStaysSilent() {
        var gain = Self.settled(at: 0.5)
        #expect(Self.play(&gain, [Float](repeating: 0, count: 1_000), to: 0.5, bits: 16).allSatisfy { $0 == 0 })
        gain = Self.settled(at: 0)
        #expect(Self.play(&gain, Self.noise(1_000), to: 0, bits: 16).allSatisfy { $0 == 0 })
    }

    @Test func theFirstAudioStartsAtItsLevel() {
        var gain = OutputGain(sampleRate: Self.rate)
        #expect(Self.play(&gain, [1, 1, 1], to: 0.1).allSatisfy { $0 == 0.1 })
    }

    /// A change takes 10 ms, however short the output's renders are, so it doesn't click.
    @Test(arguments: [32, 512, 4_096])
    func changesOverAShortRamp(render: Int) {
        var gain = Self.settled(at: 1)
        let output = Self.play(&gain, [Float](repeating: 1, count: 4_800), to: 0.25, render: render)
        let left = stride(from: 0, to: output.count, by: 2).map { output[$0] }
        let largest = zip(left, left.dropFirst()).map { abs($1 - $0) }.max()!
        #expect(largest < 0.002)
        #expect(left[479] < 0.26)
        #expect(left[480...].allSatisfy { $0 == 0.25 })
    }
}
