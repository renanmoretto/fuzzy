import Testing
@testable import FXCore

@Test func gateMutesNoiseBelowThreshold() {
    let g = NoiseGate()
    g.thresholdDB = -40
    g.prepare(sampleRate: sr)
    let out = run(g, sine(freq: 200, amp: 0.001, count: 48000))
    #expect(peakOf(out[24000...]) < 0.0001)
}

@Test func gatePassesLoudSignal() {
    let g = NoiseGate()
    g.thresholdDB = -40
    g.prepare(sampleRate: sr)
    let input = sine(freq: 200, amp: 0.5, count: 48000)
    let out = run(g, input)
    #expect(peakOf(out[24000...]) > 0.49)
}

@Test func overdriveIsBoundedByLevel() {
    let d = Overdrive()
    d.drive = 1
    d.tone = 1
    d.level = 0.5
    d.prepare(sampleRate: sr)
    let out = run(d, sine(freq: 200, amp: 1, count: 48000))
    #expect(peakOf(out) <= 0.5 + 1e-4)
    #expect(peakOf(out[24000...]) > 0.3)
}

@Test func overdriveAddsGainToQuietSignal() {
    let d = Overdrive()
    d.drive = 0.8
    d.tone = 1
    d.level = 1
    d.prepare(sampleRate: sr)
    let out = run(d, sine(freq: 300, amp: 0.05, count: 48000))
    #expect(peakOf(out[24000...]) > 0.5)
}

@Test func delayEchoesImpulseAtDelayTime() {
    let d = Delay()
    d.timeMs = 100
    d.feedback = 0
    d.mix = 0.5
    d.prepare(sampleRate: sr)
    var input = [Float](repeating: 0, count: 10000)
    input[0] = 1
    let out = run(d, input)
    #expect(out[0] == 1)
    #expect(abs(out[4800] - 0.5) < 1e-6)
    #expect(peakOf(out[1..<4800]) == 0)
    #expect(peakOf(out[4801...]) == 0)
}

@Test func delayFeedbackRepeats() {
    let d = Delay()
    d.timeMs = 10
    d.feedback = 0.5
    d.mix = 1
    d.prepare(sampleRate: sr)
    var input = [Float](repeating: 0, count: 2000)
    input[0] = 1
    let out = run(d, input)
    #expect(abs(out[480] - 1) < 1e-6)
    #expect(abs(out[960] - 0.5) < 1e-6)
}

@Test func reverbProducesDecayingTail() {
    let r = Reverb()
    r.mix = 1
    r.prepare(sampleRate: sr)
    var input = [Float](repeating: 0, count: 48000 * 4)
    input[0] = 1
    let out = run(r, input)
    #expect(out.allSatisfy { $0.isFinite })
    #expect(peakOf(out[2000..<12000]) > 0.001)
    #expect(peakOf(out[(48000 * 3)...]) < peakOf(out[2000..<12000]))
}

@Test func volumeAppliesGain() {
    let v = Volume()
    v.db = -6
    v.prepare(sampleRate: sr)
    let out = run(v, [Float](repeating: 1, count: 4800))
    #expect(abs(out.last! - dbToGain(-6)) < 1e-3)
}

@Test func chainBypassIsIdentity() {
    let c = FXChain()
    c.prepare(sampleRate: sr)
    c.bypass = true
    let input = sine(freq: 440, amp: 0.3, count: 4800)
    var out = input
    out.withUnsafeMutableBufferPointer { c.process($0.baseAddress!, count: $0.count) }
    #expect(out == input)
}

@Test func chainClampsAndKillsNaN() {
    let c = FXChain()
    c.prepare(sampleRate: sr)
    c.volume.db = 12
    c.delay.enabled = true
    c.reverb.enabled = true
    var input = sine(freq: 100, amp: 1, count: 48000)
    input[100] = .nan
    var data = input
    data.withUnsafeMutableBufferPointer { c.process($0.baseAddress!, count: $0.count) }
    #expect(data.allSatisfy { $0.isFinite && abs($0) <= 1 })
}

@Test func peakFindsMaxAbs() {
    let x: [Float] = [0.1, -0.7, 0.3]
    #expect(x.withUnsafeBufferPointer { peak($0.baseAddress!, count: 3) } == 0.7)
}
