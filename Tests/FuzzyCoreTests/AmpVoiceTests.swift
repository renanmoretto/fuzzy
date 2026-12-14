import Testing
import Darwin
@testable import FuzzyCore

private func amp(_ voice: Float, gain: Float = 0.5) -> Amp {
    let a = Amp()
    a.voice = voice
    a.gain = gain
    a.reverb = 0
    a.prepare(sampleRate: sr)
    return a
}

private func tone(_ a: Amp, _ freq: Double, amp level: Float) -> Double {
    let out = run(a, sine(freq: freq, amp: level, count: 24000))
    return magnitude(out[12000...], freq: freq)
}

@Test func plexiHasMoreMidsThanBlackface() {
    let ratio = { (v: Float) -> Double in tone(amp(v, gain: 0), 700, amp: 0.002) / tone(amp(v, gain: 0), 150, amp: 0.002) }
    #expect(ratio(1) > ratio(0) * 1.5)
}

@Test func plexiBreaksUpMoreAtSameGain() {
    let thirds = { (v: Float) -> Double in
        let a = amp(v, gain: 0.5)
        let out = run(a, sine(freq: 196, amp: 0.1, count: 24000))
        return magnitude(out[12000...], freq: 588) / magnitude(out[12000...], freq: 196)
    }
    #expect(thirds(1) > thirds(0))
}

@Test(arguments: [Float(0), 1])
func ampVoicesStayBounded(voice: Float) {
    let a = amp(voice, gain: 1)
    a.master = 1
    let out = run(a, sine(freq: 110, amp: 1, count: 24000))
    #expect(peakOf(out) < 2)
    #expect(out.allSatisfy { $0.isFinite })
}

@Test func voicesAreSimilarlyLoud() {
    var pluck = sine(freq: 196, amp: 0.3, count: 48000)
    for i in pluck.indices { pluck[i] *= Float(exp(-Double(i) / sr / 1.5)) }
    let bf = rms(run(amp(0), pluck))
    let px = rms(run(amp(1), pluck))
    let diff = 20 * log10(px / bf)
    #expect(abs(diff) < 3, "Plexi is \(diff) dB vs Blackface")
}
