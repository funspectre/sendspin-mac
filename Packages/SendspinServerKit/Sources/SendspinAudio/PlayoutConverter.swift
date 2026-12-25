import SendspinServerKit

/// Converts audio to an output's rate, in stereo, and gives each block its play time.
struct PlayoutConverter {
    /// Input that strays this far from the running timeline is a jump, and starts it again.
    static let jumpUs: Int64 = 10_000

    private var resampler: Resampler?
    private var sourceRate = 0
    private var outputRate = 0
    private var anchorUs: Int64?
    private var framesIn: Int64 = 0
    private var framesOut: Int64 = 0

    /// The next audio starts a new timeline.
    mutating func restart() {
        anchorUs = nil
    }

    /// Nil if the needed sample-rate converter can't be created.
    mutating func convert(_ pcm: PCMBuffer, timestampUs: Int64, to rate: Int) -> (samples: [Float], startUs: Int64)? {
        if pcm.sampleRate != sourceRate || rate != outputRate {
            resampler = nil
            anchorUs = nil
            sourceRate = pcm.sampleRate
            outputRate = rate
        }
        if resampler == nil, sourceRate != rate {
            resampler = Resampler(from: sourceRate, to: rate, channels: PlayoutBuffer.channels)
            guard resampler != nil else { return nil }
        }
        // By the input's frames: the converter holds some back, which isn't a jump. And before
        // converting, as a restart empties the converter.
        let expectedUs = anchorUs.map { $0 + framesIn * 1_000_000 / Int64(sourceRate) }
        if expectedUs.map({ abs($0 - timestampUs) > Self.jumpUs }) ?? true {
            anchorUs = timestampUs
            framesIn = 0
            framesOut = 0
            resampler?.reset()
        }
        framesIn += Int64(pcm.frameCount)

        var samples = LocalPlayer.stereo(pcm.samples, channels: pcm.channels)
        if let resampler { samples = resampler.process(samples) }
        // From a running frame count, as the converter changes block lengths.
        let startUs = anchorUs! + framesOut * 1_000_000 / Int64(rate)
        framesOut += Int64(samples.count / PlayoutBuffer.channels)
        return (samples, startUs)
    }
}
