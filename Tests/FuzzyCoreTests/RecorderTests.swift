import Testing
import Darwin
@testable import FuzzyCore

@Test(arguments: [44100.0, 48000.0])
func recorderWritesPlayableM4A(rate sr: Double) throws {
    let url = tempM4A()
    defer { removeFile(url) }
    let ring = RingBuffer(capacity: 1 << 17)
    let rec = try Recorder(url: url, sampleRate: sr, source: ring)
    rec.start()
    var phase: Float = 0
    var block = [Float](repeating: 0, count: Int(sr) / 100)
    for _ in 0..<200 {
        for i in 0..<block.count {
            block[i] = 0.5 * sinf(phase)
            phase += 2 * .pi * 440 / Float(sr)
        }
        block.withUnsafeBufferPointer { _ = ring.write($0.baseAddress!, count: $0.count) }
    }
    let secs = rec.stop()
    #expect(abs(secs - 2.0) < 0.01)

    let (rate, samples) = try readAudioFile(url)
    #expect(rate == sr)
    #expect(abs(Double(samples.count) / rate - 2.0) < 0.1)
    let mid = Array(samples[Int(sr / 2)..<Int(sr * 1.5)])
    #expect(abs(rms(mid) - 0.3536) < 0.05)
    #expect(magnitude(mid[...], freq: 440 * 48000 / sr) > magnitude(mid[...], freq: 880 * 48000 / sr) * 10)
}

@Test func recorderFileNameIsSafe() {
    let url = recorderURL("SRV / Blues: v2")
    #expect(url.pathExtension == "m4a")
    #expect(!url.lastPathComponent.contains("/"))
    #expect(!url.lastPathComponent.contains(":"))
    #expect(url.path.contains("Music/FXHub"))
}
