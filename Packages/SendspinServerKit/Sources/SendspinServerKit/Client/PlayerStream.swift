import Foundation

/// The clock of the server this Mac plays for, as the time filter has it.
public struct RemoteClock: Sendable {
    private let filter: TimeFilter

    init(_ filter: TimeFilter) {
        self.filter = filter
    }

    /// A time of this Mac's clock in the server's, µs.
    public func serverTime(hostUs: Int64) -> Int64 {
        filter.serverTime(fromClient: hostUs)
    }
}

/// Plays a server's audio on this Mac (`player@v1`): each block at its time on that server's clock.
public protocol PlayerOutput: GroupOutput {
    /// How far ahead of its play time audio has to reach the output.
    var requiredLeadMs: Int { get }
    var isMuted: Bool { get set }
    /// The server's clock, as last measured: `play`'s timestamps are on it.
    func follow(_ clock: RemoteClock)
}

/// The audio a server sent ahead, kept encoded until shortly before it's due: servers fill
/// `buffer_capacity`, which can be many seconds (roles/player/v1.md, Player buffer accounting).
struct PlayerStream {
    /// One sample rate, so the server resamples: switching rates here would leave a gap
    /// (roles/player/v1.md, stream/start).
    static let supportedFormats = [
        AudioFormatSpec(codec: .flac, channels: 2, sampleRate: 48_000, bitDepth: 24),
        AudioFormatSpec(codec: .flac, channels: 2, sampleRate: 48_000, bitDepth: 16),
        AudioFormatSpec(codec: .pcm, channels: 2, sampleRate: 48_000, bitDepth: 16),
    ]
    static let bufferCapacity = 2_000_000

    private struct Chunk {
        var timestampUs: Int64
        var payload: Data
        /// Of the format in effect when it came.
        var decoder: SourceDecoder
    }

    private var decoder: SourceDecoder
    private var queue: [Chunk] = []
    /// Where the audio handed out ends: it can't be taken back, so later chunks start there.
    private var handedOutUntilUs: Int64?

    /// Fails for a format we didn't list, a protocol error.
    init?(format: SourceFormat) {
        guard let decoder = Self.decoder(for: format) else { return nil }
        self.decoder = decoder
    }

    private static func decoder(for format: SourceFormat) -> SourceDecoder? {
        guard supportedFormats.contains(where: {
            $0.codec == format.codec && $0.channels == format.channels && $0.sampleRate == format.sampleRate
                && $0.bitDepth == format.bitDepth
        }), format.codec != AudioCodec.flac.rawValue || format.codecHeader?.count == 42 else { return nil }
        return SourceDecoder(format: format)
    }

    /// A stream/start on the open stream: what's queued keeps its own format.
    mutating func change(to format: SourceFormat) -> Bool {
        guard format != decoder.format else { return true }
        guard let decoder = Self.decoder(for: format) else { return false }
        self.decoder = decoder
        return true
    }

    mutating func receive(_ payload: Data, timestampUs: Int64) {
        queue.append(Chunk(timestampUs: timestampUs, payload: payload, decoder: decoder))
    }

    /// stream/clear: everything, or only the chunks from a time on.
    mutating func clear(fromUs: Int64?) {
        if let fromUs {
            queue.removeAll { $0.timestampUs >= fromUs }
        } else {
            queue = []
            handedOutUntilUs = nil
        }
    }

    /// The audio due before `untilUs`, decoded, each block with its play time. All times are on
    /// the server's clock. Chunks that don't decode are left out.
    mutating func due(before untilUs: Int64) -> [(pcm: PCMBuffer, timestampUs: Int64)] {
        let count = queue.firstIndex { $0.timestampUs >= untilUs } ?? queue.count
        let chunks = queue.prefix(count)
        queue.removeFirst(count)
        var blocks: [(pcm: PCMBuffer, timestampUs: Int64)] = []
        for chunk in chunks {
            guard var samples = chunk.decoder.decode(chunk.payload), !samples.isEmpty else { continue }
            let format = chunk.decoder.format
            var timestampUs = chunk.timestampUs
            // After a clear from a time on, the new audio may overlap what was handed out.
            if let handedOutUntilUs, handedOutUntilUs - timestampUs > 1_000 {
                let overlap = Int((handedOutUntilUs - timestampUs) * Int64(format.sampleRate) / 1_000_000)
                guard overlap * format.channels < samples.count else { continue }
                samples.removeFirst(overlap * format.channels)
                timestampUs = handedOutUntilUs
            }
            let pcm = PCMBuffer(samples: samples, sampleRate: format.sampleRate, channels: format.channels)
            handedOutUntilUs = timestampUs + pcm.durationUs
            blocks.append((pcm, timestampUs))
        }
        return blocks
    }
}

/// Binary message type of player audio chunks (roles/player/v1.md).
enum PlayerAudioChunk {
    static let messageType: UInt8 = 4

    /// What follows the type byte: the play time in the server's clock (big-endian µs), the
    /// lead it was sent with (32 bits), then the encoded audio. Nil when it's too short.
    static func parse(_ body: Data) -> (timestampUs: Int64, payload: Data)? {
        guard body.count >= 12 else { return nil }
        let timestamp = body.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return (Int64(bitPattern: timestamp), Data(body.dropFirst(12)))
    }
}
