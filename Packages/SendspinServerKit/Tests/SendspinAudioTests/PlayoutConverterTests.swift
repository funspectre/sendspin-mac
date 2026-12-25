import Foundation
import Testing
@testable import SendspinAudio
import SendspinServerKit

struct PlayoutConverterTests {
    private static let toneHz = 450.0

    private static func tone(from start: Int, frames: Int, rate: Int = 48_000) -> PCMBuffer {
        let samples = (start..<start + frames).flatMap { frame -> [Float] in
            let value = Float(0.5 * sin(2 * .pi * toneHz * Double(frame) / Double(rate)))
            return [value, value]
        }
        return PCMBuffer(samples: samples, sampleRate: rate, channels: 2)
    }

    /// Where the left channel leaves the tone: a sine follows from its two samples before.
    private static func clicks(in samples: [Float], rate: Int) -> [Int] {
        let left = stride(from: 0, to: samples.count, by: 2).map { samples[$0] }
        let factor = Float(2 * cos(2 * .pi * toneHz / Double(rate)))
        return (200..<left.count - 1).filter { abs(left[$0 + 1] + left[$0 - 1] - factor * left[$0]) > 0.001 }
    }

    /// 4,608 frames is FFmpeg's FLAC block at 48 kHz, so what Music Assistant sends.
    @Test(arguments: [960, 1_200, 4_096, 4_608, 7_200])
    func blocksOfAnyLengthJoin(blockFrames: Int) throws {
        var converter = PlayoutConverter()
        var output: [Float] = []
        var strays = 0
        for block in 0..<40 {
            let start = block * blockFrames
            let result = converter.convert(
                Self.tone(from: start, frames: blockFrames), timestampUs: Int64(start) * 1_000_000 / 48_000, to: 44_100)
            let converted = try #require(result)
            if abs(converted.startUs - Int64(output.count / 2) * 1_000_000 / 44_100) > 1 { strays += 1 }
            output += converted.samples
        }
        #expect(strays == 0)
        #expect(Self.clicks(in: output, rate: 44_100).isEmpty)
    }

    @Test func aJumpStartsAtItsOwnTime() throws {
        var converter = PlayoutConverter()
        _ = converter.convert(Self.tone(from: 0, frames: 4_608), timestampUs: 0, to: 44_100)
        let atTheJump = converter.convert(Self.tone(from: 0, frames: 4_608), timestampUs: 1_000_000, to: 44_100)
        let jumped = try #require(atTheJump)
        #expect(jumped.startUs == 1_000_000)
        let afterIt = converter.convert(Self.tone(from: 4_608, frames: 4_608), timestampUs: 1_096_000, to: 44_100)
        let next = try #require(afterIt)
        #expect(next.startUs == 1_000_000 + Int64(jumped.samples.count / 2) * 1_000_000 / 44_100)
        #expect(Self.clicks(in: jumped.samples + next.samples, rate: 44_100).isEmpty)
    }

    @Test func followsANewOutputRate() throws {
        var converter = PlayoutConverter()
        _ = converter.convert(Self.tone(from: 0, frames: 4_800), timestampUs: 0, to: 44_100)
        var output: [Float] = []
        for block in 0..<10 {
            let result = converter.convert(Self.tone(from: block * 4_800, frames: 4_800),
                                           timestampUs: 100_000 * Int64(block + 1), to: 96_000)
            output += try #require(result).samples
        }
        #expect(Self.clicks(in: output, rate: 96_000).isEmpty)
    }
}
