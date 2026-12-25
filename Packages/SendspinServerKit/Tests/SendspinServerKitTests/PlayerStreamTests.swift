import Foundation
import Testing
@testable import SendspinServerKit

struct PlayerStreamTests {
    static let pcm = SourceFormat(codec: "pcm", channels: 2, sampleRate: 48_000, bitDepth: 16)
    static let chunkUs: Int64 = 20_000

    /// 20 ms of stereo 16-bit PCM, every sample `value` / 32768.
    static func chunk(_ value: Int16) -> Data {
        var data = Data()
        for _ in 0..<960 * 2 { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    /// `count` chunks from time 0, numbered from 1.
    static func stream(chunks count: Int) throws -> PlayerStream {
        var stream = try #require(PlayerStream(format: pcm))
        for i in 0..<count { stream.receive(chunk(Int16(i + 1)), timestampUs: Int64(i) * chunkUs) }
        return stream
    }

    static func number(_ block: (pcm: PCMBuffer, timestampUs: Int64)) -> Int { Int(block.pcm.samples[0] * 32_768) }

    @Test func handsOutOnlyWhatIsDue() throws {
        var stream = try Self.stream(chunks: 5)
        let first = stream.due(before: 40_000)
        #expect(first.map(\.timestampUs) == [0, 20_000])
        #expect(first.map(Self.number) == [1, 2])
        #expect(first.allSatisfy { $0.pcm.frameCount == 960 })
        let again = stream.due(before: 40_000)
        #expect(again.isEmpty)
        let rest = stream.due(before: 1_000_000)
        #expect(rest.map(Self.number) == [3, 4, 5])
    }

    @Test func aClearDropsEverythingAndStartsANewTimeline() throws {
        var stream = try Self.stream(chunks: 5)
        _ = stream.due(before: 60_000)
        stream.clear(fromUs: nil)
        stream.receive(Self.chunk(9), timestampUs: 10_000)
        let blocks = stream.due(before: 1_000_000)
        #expect(blocks.map(Self.number) == [9])
        #expect(blocks.first?.timestampUs == 10_000)
        #expect(blocks.first?.pcm.frameCount == 960)
    }

    @Test func aClearFromATimeKeepsWhatComesBefore() throws {
        var stream = try Self.stream(chunks: 5)
        stream.clear(fromUs: 40_000)
        stream.receive(Self.chunk(9), timestampUs: 40_000)
        let blocks = stream.due(before: 1_000_000)
        #expect(blocks.map(Self.number) == [1, 2, 9])
    }

    /// What was handed out still plays, so new audio is cut to start where it ends.
    @Test func newAudioDoesNotOverlapWhatWasHandedOut() throws {
        var stream = try Self.stream(chunks: 5)
        _ = stream.due(before: 60_000)  // handed out until 60 ms
        stream.clear(fromUs: 20_000)
        stream.receive(Self.chunk(7), timestampUs: 20_000)  // wholly before the end
        stream.receive(Self.chunk(8), timestampUs: 50_000)  // 10 ms of it before the end
        let blocks = stream.due(before: 1_000_000)
        #expect(blocks.map(Self.number) == [8])
        #expect(blocks.first?.timestampUs == 60_000)
        #expect(blocks.first?.pcm.frameCount == 480)
    }

    @Test func queuedAudioKeepsItsFormat() throws {
        let source = PCMBuffer(samples: [Float](repeating: 0.25, count: 4_800 * 2), sampleRate: 48_000, channels: 2)
        let spec = AudioFormatSpec(codec: .flac, channels: 2, sampleRate: 48_000, bitDepth: 24)
        var encoder = try #require(PlayerAudioPipeline(format: spec, sourceRate: 48_000, sourceChannels: 2))
        let encoded = encoder.process(source, timestampUs: 20_000)
        #expect(!encoded.isEmpty)

        var stream = try Self.stream(chunks: 1)
        let flac = SourceFormat(codec: "flac", channels: 2, sampleRate: 48_000, bitDepth: 24,
                                codecHeader: encoder.codecHeader)
        let changed = stream.change(to: flac)
        #expect(changed)
        for chunk in encoded { stream.receive(chunk.payload, timestampUs: chunk.timestampUs) }
        let blocks = stream.due(before: 1_000_000)
        #expect(blocks.count == 1 + encoded.count)
        #expect(Self.number(blocks[0]) == 1)
        #expect(blocks.dropFirst().allSatisfy { abs($0.pcm.samples[100] - 0.25) < 1e-4 })
    }

    @Test func refusesFormatsItDidNotList() throws {
        var other = Self.pcm
        other.sampleRate = 44_100
        #expect(PlayerStream(format: other) == nil)
        // FLAC needs a header of exactly 42 bytes.
        let flac = SourceFormat(codec: "flac", channels: 2, sampleRate: 48_000, bitDepth: 16)
        #expect(PlayerStream(format: flac) == nil)
        var stream = try Self.stream(chunks: 0)
        let changed = stream.change(to: other)
        #expect(!changed)
    }

    @Test func parsesTheChunkHeader() throws {
        let body = Data([0, 0, 0, 0, 0, 0, 1, 2, 9, 9, 9, 9, 42])
        let chunk = try #require(PlayerAudioChunk.parse(body))
        #expect(chunk.timestampUs == 258)
        #expect(chunk.payload == Data([42]))
        #expect(PlayerAudioChunk.parse(Data(count: 11)) == nil)
    }
}
