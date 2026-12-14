import Darwin
import Testing
@testable import FuzzyCore

func guitarLike(freq: Double, count: Int, sampleRate: Double = 48000) -> [Float] {
    (0..<count).map { i in
        let t = Double(i) / sampleRate
        var s = 0.0
        for h in 1...6 { s += sin(2 * .pi * freq * Double(h) * t) / Double(h) }
        return Float(0.2 * s)
    }
}

func cents(_ a: Double, _ b: Double) -> Double { 1200 * log2(a / b) }

@Test(arguments: [73.42, 82.41, 110.0, 146.83, 196.0, 246.94, 329.63, 440.0, 659.25])
func detectsGuitarPitches(freq: Double) {
    let x = guitarLike(freq: freq, count: Tuner.windowSize)
    let f = x.withUnsafeBufferPointer { PitchDetector.detect($0.baseAddress!, count: $0.count, sampleRate: 48000) }
    #expect(f != nil)
    #expect(abs(cents(f ?? 0, freq)) < 2)
}

@Test func silenceHasNoPitch() {
    let t = Tuner()
    t.push([Float](repeating: 0, count: Tuner.windowSize))
    for _ in 0..<6 { t.update() }
    #expect(t.reading == nil)
}

@Test func noiseHasNoPitch() {
    var g = SystemRandomNumberGenerator()
    let x = (0..<Tuner.windowSize).map { _ in Float.random(in: -0.3...0.3, using: &g) }
    let f = x.withUnsafeBufferPointer { PitchDetector.detect($0.baseAddress!, count: $0.count, sampleRate: 48000) }
    #expect(f == nil)
}

@Test func noteMath() {
    let a = TunerReading(frequency: 440)
    #expect(a.note == "A" && a.octave == 4 && abs(a.cents) < 1e-9)
    let e = TunerReading(frequency: 82.41)
    #expect(e.note == "E" && e.octave == 2 && abs(e.cents) < 1)
    let sharp = TunerReading(frequency: 440 * pow(2, 10.0 / 1200))
    #expect(sharp.note == "A" && abs(sharp.cents - 10) < 1e-6)
    let flatB = TunerReading(frequency: 246.94 * pow(2, -30.0 / 1200))
    #expect(flatB.note == "B" && abs(flatB.cents + 30) < 0.1)
}

@Test func tunerReadsFromRingAndReportsNote() {
    let ring = RingBuffer(capacity: 16384)
    let t = Tuner()
    let x = guitarLike(freq: 196, count: 8192)
    x.withUnsafeBufferPointer { _ = ring.write($0.baseAddress!, count: $0.count) }
    t.push(from: ring)
    let r = t.update()
    #expect(r?.note == "G" && r?.octave == 3)
    #expect(abs(r?.cents ?? 99) < 2)
}
