import Testing
import Darwin
@testable import FuzzyCore

private func rotary(fast: Bool, depth: Float = 0.7) -> Rotary {
    let r = Rotary()
    r.speed = fast ? 1 : 0
    r.depth = depth
    r.prepare(sampleRate: sr)
    return r
}

private func envelope(_ x: [Float], windowMs: Double = 10) -> [Float] {
    let w = Int(sr * windowMs / 1000)
    return stride(from: 0, to: x.count - w, by: w).map { rms(x[$0..<$0 + w]) }
}

private func modulationHz(_ env: [Float], seconds: Double) -> Double {
    let mean = env.reduce(0, +) / Float(env.count)
    var crossings = 0
    for i in 1..<env.count where (env[i - 1] - mean) * (env[i] - mean) < 0 { crossings += 1 }
    return Double(crossings) / 2 / seconds
}

@Test func slowHornSwirlsAtChoraleSpeed() {
    let out = run(rotary(fast: false), sine(freq: 2000, amp: 0.3, count: Int(sr * 5)))
    let env = Array(envelope(out)[20...])
    #expect(env.max()! / env.min()! > 1.3)
    let hz = modulationHz(env, seconds: 4.8)
    #expect(hz > 0.5 && hz < 1.3, "slow swirl at \(hz) Hz")
}

@Test func fastHornSpinsAtTremoloSpeed() {
    let out = run(rotary(fast: true), sine(freq: 2000, amp: 0.3, count: Int(sr * 3)))
    let hz = modulationHz(Array(envelope(out, windowMs: 5)[20...]), seconds: 2.9)
    #expect(hz > 5 && hz < 9, "fast swirl at \(hz) Hz")
}

@Test func switchingSpeedRampsLikeARealRotor() {
    let r = rotary(fast: false)
    _ = run(r, sine(freq: 300, amp: 0.3, count: 4800))
    r.speed = 1
    _ = run(r, sine(freq: 300, amp: 0.3, count: Int(sr * 0.3)))
    #expect(r.hornHz > 1.5 && r.hornHz < Rotary.fastHorn - 1)
    #expect(r.drumHz < r.hornHz)
    _ = run(r, sine(freq: 300, amp: 0.3, count: Int(sr * 8)))
    #expect(abs(r.hornHz - Rotary.fastHorn) < 0.1)
    #expect(abs(r.drumHz - Rotary.fastDrum) < 0.3)
}

@Test(arguments: [false, true])
func rotaryKeepsLevelAndStaysBounded(fast: Bool) {
    var pluck = sine(freq: 196, amp: 0.3, count: 96000)
    for i in pluck.indices { pluck[i] += 0.1 * Float(sin(2 * Double.pi * 1568 * Double(i) / sr)) }
    let out = run(rotary(fast: fast), pluck)
    let diff = 20 * log10(rms(out[4800...]) / rms(pluck[4800...]))
    #expect(abs(diff) < 3, "rotary changes level by \(diff) dB")
    #expect(out.allSatisfy { $0.isFinite })
    #expect(peakOf(out) < 1)
}

@Test func zeroDepthIsSteady() {
    let out = run(rotary(fast: true, depth: 0), sine(freq: 2000, amp: 0.3, count: 48000))
    let env = Array(envelope(out)[20...])
    #expect(env.max()! / env.min()! < 1.05)
}
