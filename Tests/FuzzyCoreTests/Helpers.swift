import Foundation
@testable import FuzzyCore

let sr: Double = 48000

func sine(freq: Double, amp: Float, count: Int) -> [Float] {
    (0..<count).map { amp * Float(sin(2 * Double.pi * freq * Double($0) / sr)) }
}

func run(_ fx: Effect, _ input: [Float], block: Int = 64) -> [Float] {
    var data = input
    data.withUnsafeMutableBufferPointer { p in
        var i = 0
        while i < p.count {
            let n = min(block, p.count - i)
            fx.process(p.baseAddress! + i, count: n)
            i += n
        }
    }
    return data
}

func peakOf(_ x: ArraySlice<Float>) -> Float { x.map { abs($0) }.max() ?? 0 }
func peakOf(_ x: [Float]) -> Float { peakOf(x[...]) }

func rms(_ x: ArraySlice<Float>) -> Float { sqrtf(x.reduce(0) { $0 + $1 * $1 } / Float(max(x.count, 1))) }
func rms(_ x: [Float]) -> Float { rms(x[...]) }

func magnitude(_ x: ArraySlice<Float>, freq: Double) -> Double {
    let w = 2 * Double.pi * freq / sr
    var re = 0.0, im = 0.0
    for (i, v) in x.enumerated() {
        re += Double(v) * cos(w * Double(i))
        im -= Double(v) * sin(w * Double(i))
    }
    return 2 * sqrt(re * re + im * im) / Double(x.count)
}

func prepared(_ p: Pedal) -> Pedal {
    p.prepare(sampleRate: sr)
    return p
}

func toneGain(_ p: Pedal, freq: Double, amp: Float = 0.01) -> Double {
    let fx = prepared(p)
    let out = run(fx, sine(freq: freq, amp: amp, count: 24000))
    return magnitude(out[12000...], freq: freq) / Double(amp)
}

func tempFileURL() -> URL {
    URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fuzzy-test-\(UUID()).json")
}

func removeFile(_ url: URL) { try? FileManager.default.removeItem(at: url) }

import AVFoundation

func readAudioFile(_ url: URL) throws -> (rate: Double, samples: [Float]) {
    let f = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: buf)
    return (f.processingFormat.sampleRate, Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))))
}

func recorderURL(_ template: String) -> URL { Recorder.defaultURL(template: template) }

func tempM4A() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("fuzzy-rec-\(UUID().uuidString).m4a")
}
