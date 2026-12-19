import AVFoundation
import Foundation
import Synchronization

public final class Recorder {
    public let url: URL
    public let sampleRate: Double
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
    private var failed = false

    public var framesWritten: Int { written.load(ordering: .relaxed) }
    public var seconds: Double { Double(framesWritten) / sampleRate }

    public convenience init(url: URL, engine: AudioEngine, macAudioDB: Float?) throws {
        guard let macAudioDB else {
            try self.init(url: url, sampleRate: engine.sampleRate, source: engine.recordTap)
            return
        }
        let capture = MacAudioCapture()
        let mix = try capture.start(engine: engine, levelDB: macAudioDB)
        try self.init(url: url, sampleRate: engine.sampleRate, source: engine.recordTap, mix: mix)
        self.capture = capture
    }

    public convenience init(url: URL, sampleRate: Double, source: RingBuffer, bitRate: Int = 192_000) throws {
        try self.init(url: url, sampleRate: sampleRate, source: source, bitRate: bitRate, mix: nil)
    }

    init(url: URL, sampleRate: Double, source: RingBuffer, bitRate: Int = 192_000, mix: MacAudioMix?) throws {
        self.url = url
        self.sampleRate = sampleRate
        self.source = source
        self.mix = mix
        let channels: AVAudioChannelCount = mix == nil ? 1 : 2
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)!
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: bitRate,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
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
        }
        capture = nil
        Log.info(String(format: "recorder stopped %@ frames=%d seconds=%.1f failed=%@", url.lastPathComponent, framesWritten, seconds, failed ? "yes" : "no"))
        return seconds
    }

    private func drain(final: Bool = false) {
        guard !failed, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        // Leave 100 ms for the tap to deliver matching timestamps. Monitoring stays live.
        let reserve = final || mix == nil ? 0 : Int(sampleRate / 10)
        while source.available > reserve {
            let planes = buf.floatChannelData!
            let n = source.read(planes[0], count: min(Int(chunk), source.available - reserve))
            mix?.mix(left: planes[0], right: planes[1], offset: framesWritten, count: n, rate: sampleRate)
            buf.frameLength = AVAudioFrameCount(n)
            do {
                try file.write(from: buf)
                written.add(n, ordering: .relaxed)
            } catch {
                failed = true
                Log.error("recorder write failed: \(error)")
                return
            }
        }
    }

    public static func defaultURL(template: String, date: Date = Date()) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safe = template.map { "/:\\\\".contains($0) ? "-" : $0 }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Fuzzy")
        return dir.appendingPathComponent("\(f.string(from: date)) \(String(safe)).m4a")
    }
}
