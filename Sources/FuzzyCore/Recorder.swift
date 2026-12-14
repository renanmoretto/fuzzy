import AVFoundation
import Foundation
import Synchronization

public final class Recorder {
    public let url: URL
    public let sampleRate: Double
    private let file: AVAudioFile
    private let source: RingBuffer
    private let format: AVAudioFormat
    private let queue = DispatchQueue(label: "fuzzy.recorder", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private let chunk: AVAudioFrameCount = 4096
    private let written = Atomic<Int>(0)
    private var failed = false

    public var framesWritten: Int { written.load(ordering: .relaxed) }
    public var seconds: Double { Double(framesWritten) / sampleRate }

    public init(url: URL, sampleRate: Double, source: RingBuffer, bitRate: Int = 192_000) throws {
        self.url = url
        self.sampleRate = sampleRate
        self.source = source
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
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
            drain()
            file.close()
        }
        Log.info(String(format: "recorder stopped %@ frames=%d seconds=%.1f failed=%@", url.lastPathComponent, framesWritten, seconds, failed ? "yes" : "no"))
        return seconds
    }

    private func drain() {
        guard !failed, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        while source.available > 0 {
            let n = source.read(buf.floatChannelData![0], count: Int(chunk))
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
