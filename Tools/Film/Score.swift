import AVFoundation

// The two locales share a single studio master. Preserve the dynamics and let the
// natural decay run to the end of the picture before closing the last samples.
struct Score {
    enum Failure: Error { case incompatibleTrack }
    func write(to url: URL) throws {
        let source = try AVAudioFile(forReading: file("Tour-music.wav"))
        let rate = 48_000
        guard source.length == rate * seconds, source.fileFormat.sampleRate == Double(rate),
              source.fileFormat.channelCount == 2,
              let pcm = AVAudioPCMBuffer(pcmFormat: source.processingFormat,
                                         frameCapacity: AVAudioFrameCount(source.length)) else {
            throw Failure.incompatibleTrack
        }
        try source.read(into: pcm)
        guard let channels = pcm.floatChannelData, pcm.frameLength == source.length else {
            throw Failure.incompatibleTrack
        }
        // +4.4 dB on the original Sound master gives about -16.4 LUFS. Keep the natural ending.
        for i in 0..<Int(pcm.frameLength) {
            let time = Double(i) / Double(rate)
            let gain = Float(1.65959 * glide(time, 0, 0.012) * (1 - glide(time, 38.06, 39.60)))
            channels[0][i] *= gain
            channels[1][i] *= gain
        }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(rate),
                                   channels: 2, interleaved: true)!
        let stream = try AVAudioFile(forWriting: url, settings: format.settings)
        try stream.write(from: pcm)
    }
}
