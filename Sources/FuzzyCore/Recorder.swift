import AVFoundation
import Foundation
import Synchronization

public final class Recorder {
    public let url: URL
    public let sampleRate: Double
    public let dry: Bool
    private let backing: AVAudioFile?
    private let file: AVAudioFile
    private let source: RingBuffer
    private var capture: MacAudioCapture?
    private let mix: MacAudioMix?
    public var captureDevice: AudioDeviceID? { capture?.device }
    public var macAudioDetected: Bool { mix?.hasSignal ?? false }
    private let format: AVAudioFormat
    private let queue = DispatchQueue(label: "fuzzy.recorder", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private let chunk: AVAudioFrameCount = 4096
    private let written = Atomic<Int>(0)
    public private(set) var failed = false

    public var framesWritten: Int { written.load(ordering: .relaxed) }
    public var seconds: Double { Double(framesWritten) / sampleRate }

    public convenience init(url: URL, engine: AudioEngine, macAudioDB: Float?, dry: Bool = false) throws {
        guard let macAudioDB else {
            try self.init(url: url, sampleRate: engine.sampleRate, source: engine.recordTap, mix: nil, dry: dry)
            return
        }
        let capture = MacAudioCapture()
        let mix = try capture.start(engine: engine, levelDB: macAudioDB)
        try self.init(url: url, sampleRate: engine.sampleRate, source: engine.recordTap, mix: mix, dry: dry)
        self.capture = capture
    }

    public convenience init(url: URL, sampleRate: Double, source: RingBuffer, bitRate: Int = 192_000) throws {
        try self.init(url: url, sampleRate: sampleRate, source: source, bitRate: bitRate, mix: nil)
    }

    init(url: URL, sampleRate: Double, source: RingBuffer, bitRate: Int = 192_000, mix: MacAudioMix?, dry: Bool = false) throws {
        self.dry = dry
        self.url = url
        self.sampleRate = sampleRate
        self.source = source
        self.mix = mix
        let channels: AVAudioChannelCount = dry || mix == nil ? 1 : 2
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)!
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: bitRate,
        ]
        if dry && mix != nil {
            let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
            backing = try AVAudioFile(forWriting: ReampTake.backingURL(for: url), settings: stereo.wavSettings)
        } else {
            backing = nil
        }
        file = try AVAudioFile(forWriting: url, settings: dry ? format.wavSettings : settings,
                               commonFormat: .pcmFormatFloat32, interleaved: false)
        Log.info("recorder open \(url.path) rate=\(sampleRate) bitRate=\(bitRate)")
    }

    public func start() {
        source.reset()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.drain() }
        t.resume()
        timer = t
        Log.info("recorder started")
    }

    @discardableResult
    public func stop() -> Double {
        queue.sync {
            timer?.cancel()
            timer = nil
            drain(final: true)
            file.close()
            backing?.close()
        }
        capture = nil
        Log.info(String(format: "recorder stopped %@ frames=%d seconds=%.1f failed=%@", url.lastPathComponent, framesWritten, seconds, failed ? "yes" : "no"))
        return seconds
    }

    private func drain(final: Bool = false) {
        guard !failed, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        // Leave 100 ms for the tap to deliver matching timestamps. Monitoring stays live.
        let reserve = final || mix == nil ? 0 : Int(sampleRate / 10)
        let track = backing.flatMap { AVAudioPCMBuffer(pcmFormat: $0.processingFormat, frameCapacity: chunk) }
        while source.available > reserve {
            let planes = buf.floatChannelData!
            let n = source.read(planes[0], count: min(Int(chunk), source.available - reserve))
            if let track, let data = track.floatChannelData {
                track.frameLength = AVAudioFrameCount(n)
                mix?.mix(left: data[0], right: data[1], offset: framesWritten, count: n, rate: sampleRate, backingOnly: true)
            } else if !dry {
                mix?.mix(left: planes[0], right: planes[1], offset: framesWritten, count: n, rate: sampleRate)
            }
            buf.frameLength = AVAudioFrameCount(n)
            do {
                try file.write(from: buf)
                if let track { try backing?.write(from: track) }
                written.add(n, ordering: .relaxed)
            } catch {
                failed = true
                Log.error("recorder write failed: \(error)")
                return
            }
        }
    }

    public static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Fuzzy")
    public static let takesDirectory = directory.appendingPathComponent("Dry Takes")

    public static func wavURL(template: String, dry: Bool) -> URL {
        let name = defaultURL(template: template).deletingPathExtension().lastPathComponent
        let suffix = UUID().uuidString.prefix(6)
        return (dry ? takesDirectory : directory).appendingPathComponent("\(name) \(dry ? "DI" : "Reamp") \(suffix).wav")
    }

    public static func defaultURL(template: String, date: Date = Date()) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safe = template.map { "/:\\\\".contains($0) ? "-" : $0 }
        return directory.appendingPathComponent("\(f.string(from: date)) \(String(safe)).m4a")
    }
}

extension AVAudioFormat {
    var wavSettings: [String: Any] {
        var result = settings
        result[AVLinearPCMIsNonInterleaved] = false
        return result
    }
}
