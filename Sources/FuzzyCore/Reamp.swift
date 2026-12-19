import Accelerate
import AVFoundation
import Synchronization

public enum ReampError: LocalizedError {
    case invalidTake, tooLarge, invalidBacking, invalidSelection

    public var errorDescription: String? {
        switch self {
        case .invalidTake: return "Choose a nonempty mono guitar WAV."
        case .tooLarge: return "This take exceeds the 512 MB playback limit. Open a shorter section."
        case .invalidBacking: return "The backing file must be stereo and match the guitar’s length and sample rate."
        case .invalidSelection: return "Choose a loop within the take."
        }
    }
}

public final class ReampTake {
    public let url: URL
    public let rate: Double
    public let count: Int
    public let peaks: [Float]
    public var hasBacking: Bool { backing != nil }
    private let guitar: AVAudioPCMBuffer
    private let backing: AVAudioPCMBuffer?
    fileprivate let dry: UnsafePointer<Float>
    fileprivate let left: UnsafePointer<Float>?
    fileprivate let right: UnsafePointer<Float>?

    public static func backingURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("backing.wav")
    }

    public init(url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let backingURL = Self.backingURL(for: url)
        let hasTrack = FileManager.default.fileExists(atPath: backingURL.path)
        guard file.processingFormat.channelCount == 1, file.length > 0 else { throw ReampError.invalidTake }
        guard file.length <= (512 << 20) / (hasTrack ? 12 : 4) else { throw ReampError.tooLarge }
        let frames = AVAudioFrameCount(file.length)
        func read(_ file: AVAudioFile) throws -> AVAudioPCMBuffer {
            guard let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else {
                throw ReampError.tooLarge
            }
            try file.read(into: pcm, frameCount: frames)
            if pcm.frameLength < frames {
                let extra = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384)!
                while pcm.frameLength < frames {
                    try file.read(into: extra, frameCount: min(extra.frameCapacity, frames - pcm.frameLength))
                    guard extra.frameLength > 0 else { throw ReampError.invalidTake }
                    for channel in 0..<Int(file.processingFormat.channelCount) {
                        let dst = pcm.floatChannelData![channel] + Int(pcm.frameLength)
                        dst.update(from: extra.floatChannelData![channel], count: Int(extra.frameLength))
                    }
                    pcm.frameLength += extra.frameLength
                }
            }
            return pcm
        }

        self.url = url
        rate = file.processingFormat.sampleRate
        count = Int(frames)
        guitar = try read(file)
        dry = UnsafePointer(guitar.floatChannelData![0])
        if hasTrack {
            let track = try AVAudioFile(forReading: backingURL)
            guard track.processingFormat.channelCount == 2, track.processingFormat.sampleRate == rate,
                  track.length == file.length else { throw ReampError.invalidBacking }
            let pcm = try read(track)
            backing = pcm
            left = UnsafePointer(pcm.floatChannelData![0])
            right = UnsafePointer(pcm.floatChannelData![1])
        } else {
            backing = nil
            left = nil
            right = nil
        }

        let bins = min(count, 2048)
        var values = [Float](repeating: 0, count: bins)
        for i in 0..<bins {
            let start = i * count / bins
            let length = (i + 1) * count / bins - start
            vDSP_maxmgv(dry + start, 1, &values[i], vDSP_Length(length))
        }
        let scale = max(values.max() ?? 0, 0.0001)
        peaks = values.map { $0 / scale }
    }
}

public final class ReampLoop {
    public let take: ReampTake
    private let bounds: Atomic<UInt64>
    private let playhead = Atomic<Int>(0)
    private let dryOnly = Atomic<Bool>(false)
    private let backingLevel = Atomic<Float>(0)
    private var dryMix: Float = 0
    private var cursor: Double
    private let step: Double
    private let rightTrack = UnsafeMutablePointer<Float>.allocate(capacity: AudioEngine.maxFrames)
    private let leftTrack = UnsafeMutablePointer<Float>.allocate(capacity: AudioEngine.maxFrames)

    public var position: Int { playhead.load(ordering: .relaxed) }
    public var dry: Bool {
        get { dryOnly.load(ordering: .relaxed) }
        set { dryOnly.store(newValue, ordering: .relaxed) }
    }
    public var backingGain: Float {
        get { backingLevel.load(ordering: .relaxed) }
        set { backingLevel.store(newValue, ordering: .relaxed) }
    }

    private static func pack(_ range: Range<Int>) -> UInt64 {
        UInt64(range.lowerBound) << 32 | UInt64(range.upperBound)
    }

    public init(take: ReampTake, range: Range<Int>, outputRate: Double) throws {
        guard range.lowerBound >= 0, range.upperBound <= take.count, !range.isEmpty,
              outputRate.isFinite, outputRate > 0 else { throw ReampError.invalidSelection }
        self.take = take
        bounds = Atomic(Self.pack(range))
        cursor = Double(range.lowerBound)
        step = take.rate / outputRate
        playhead.store(range.lowerBound, ordering: .relaxed)
    }

    deinit {
        leftTrack.deallocate()
        rightTrack.deallocate()
    }

    public func select(_ range: Range<Int>) {
        guard range.lowerBound >= 0, range.upperBound <= take.count, !range.isEmpty else { return }
        bounds.store(Self.pack(range), ordering: .relaxed)
    }

    func render(_ mono: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                count: Int, chain: FXChain) -> Bool {
        let packed = bounds.load(ordering: .relaxed)
        let start = Double(packed >> 32)
        let end = Double(packed & 0xffff_ffff)
        let fade = min(take.rate * 0.002, (end - start) / 4)
        let gain = backingGain * dbToGain(chain.master.db)
        let stereo = gain > 0 && take.hasBacking
        if cursor < start || cursor >= end { cursor = start }
        for i in 0..<count {
            let index = Int(cursor)
            let next = min(index + 1, Int(end) - 1)
            let fraction = Float(cursor - Double(index))
            let ramp = Float(min(1, (cursor - start) / fade, (end - cursor) / fade))
            func sample(_ channel: UnsafePointer<Float>) -> Float {
                (channel[index] + fraction * (channel[next] - channel[index])) * ramp
            }
            mono[i] = sample(take.dry)
            if stereo {
                leftTrack[i] = sample(take.left!)
                rightTrack[i] = sample(take.right!)
            }
            cursor += step
            if cursor >= end { cursor = start + (cursor - start).truncatingRemainder(dividingBy: end - start) }
        }
        playhead.store(Int(cursor), ordering: .relaxed)
        let target: Float = dry || chain.bypass ? 1 : 0
        if target > 0 || dryMix > 0 {
            right.update(from: mono, count: count)
            chain.processPedals(mono, count: count)
            let delta = Float(1 / (chain.sampleRate * 0.003))
            for i in 0..<count {
                dryMix = target > 0 ? min(1, dryMix + delta) : max(0, dryMix - delta)
                mono[i] = mono[i] * (1 - dryMix) + right[i] * dryMix
            }
            chain.processMaster(mono, count: count)
        } else {
            chain.process(mono, count: count)
        }
        if stereo {
            for i in 0..<count {
                let guitar = mono[i]
                right[i] = min(1, max(-1, 0.65 * (guitar + gain * rightTrack[i])))
                mono[i] = min(1, max(-1, 0.65 * (guitar + gain * leftTrack[i])))
            }
        }
        return stereo
    }
}

extension ReampTake {
    public func export(to url: URL, range: Range<Int>, preset: Preset, masterDB: Float,
                       backingGain: Float = 0) throws {
        let loop = try ReampLoop(take: self, range: range, outputRate: rate)
        loop.backingGain = backingGain
        let chain = FXChain()
        chain.master.db = masterDB
        chain.prepare(sampleRate: rate)
        Rig(chain: chain).load(preset)
        let stereo = hasBacking && backingGain > 0
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: stereo ? 2 : 1)!
        let block = 512
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block))!
        let left = pcm.floatChannelData![0]
        let right = stereo ? pcm.floatChannelData![1] : left
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).wav")
        defer { try? files.removeItem(at: temp) }
        let file = try AVAudioFile(forWriting: temp, settings: format.wavSettings)
        var remaining = range.count
        while remaining > 0 {
            let n = min(remaining, block)
            _ = loop.render(left, right: right, count: n, chain: chain)
            pcm.frameLength = AVAudioFrameCount(n)
            try file.write(from: pcm)
            remaining -= n
        }

        var silent = 0
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block))!
        silence.frameLength = silence.frameCapacity
        for channel in 0..<Int(format.channelCount) {
            silence.floatChannelData![channel].update(repeating: 0, count: block)
        }
        pcm.frameLength = pcm.frameCapacity
        for _ in 0..<Int(10 * rate) / block {
            left.update(repeating: 0, count: block)
            chain.process(left, count: block)
            if peak(left, count: block) < 0.00003 {
                silent += 1
                if silent * block > Int(Delay.maxSeconds * rate) { break }
                continue
            }
            for _ in 0..<silent { try file.write(from: silence) }
            silent = 0
            if stereo {
                for i in 0..<block { left[i] *= 0.65 }
                right.update(from: left, count: block)
            }
            try file.write(from: pcm)
        }
        file.close()
        try files.moveItem(at: temp, to: url)
    }
}
