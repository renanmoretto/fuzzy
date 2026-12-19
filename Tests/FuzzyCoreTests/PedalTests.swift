import Testing
@testable import FuzzyCore

@Test func screamerHasMidHump() {
    let make = { () -> Screamer in let s = Screamer(); s.drive = 0.1; s.tone = 0.3; return s }
    let low = toneGain(make(), freq: 100)
    let mid = toneGain(make(), freq: 1000)
    let high = toneGain(make(), freq: 7000)
    #expect(mid > low * 1.5)
    #expect(mid > high * 1.5)
}

@Test func screamerIsBoundedAndSymmetric() {
    let s = prepared(Screamer()) as! Screamer
    s.drive = 1
    let out = run(s, sine(freq: 220, amp: 0.8, count: 24000))
    #expect(peakOf(out) < 2.5)
    let tail = out[12000...]
    #expect(magnitude(tail, freq: 440) < magnitude(tail, freq: 660) * 0.5)
}

@Test func screamerMixBlendsCleanInputBeforeLevel() {
    let input = sine(freq: 440, amp: 0.25, count: 4800)
    func render(_ mix: Float?) -> [Float] {
        let pedal = Screamer()
        pedal.level = 0.4
        if let mix { pedal.mix = mix }
        return run(prepared(pedal), input)
    }
    let wet = render(nil)
    #expect(wet == render(1))
    let clean = render(0)
    #expect(clean == input.map { $0 * 0.8 })
    let blend = render(0.25)
    #expect(input.indices.allSatisfy { abs(blend[$0] - (0.75 * clean[$0] + 0.25 * wet[$0])) < 1e-6 })
}

@Test func fuzzAddsEvenHarmonicsAndStaysBounded() {
    let f = prepared(Fuzz())
    let out = run(f, sine(freq: 220, amp: 0.3, count: 24000))
    let tail = out[12000...]
    #expect(peakOf(out) <= 1.7)
    #expect(magnitude(tail, freq: 440) > magnitude(tail, freq: 220) * 0.05)
    #expect(magnitude(tail, freq: 660) > 0.01)
}

@Test func vibeVibratoKeepsLevelAndChorusModulates() {
    let v = Vibe()
    v.mode = 1
    v.level = 0.5
    let input = sine(freq: 440, amp: 0.5, count: 48000)
    let out = run(prepared(v), input)
    #expect(abs(rms(out[4800...]) - rms(input[4800...])) < 0.05)

    let c = Vibe()
    c.mode = 0
    c.speed = 2
    c.intensity = 1
    let co = run(prepared(c), input)
    let blocks = stride(from: 4800, to: 48000, by: 480).map { rms(co[$0..<($0 + 480)]) }
    #expect((blocks.max() ?? 0) - (blocks.min() ?? 0) > 0.05)
}

@Test func autoWahOpensWithLouderSignal() {
    let quiet = AutoWah()
    _ = run(prepared(quiet), sine(freq: 200, amp: 0.002, count: 4800))
    let loud = AutoWah()
    _ = run(prepared(loud), sine(freq: 200, amp: 0.3, count: 4800))
    #expect(quiet.cutoff < 500)
    #expect(loud.cutoff > 1500)
}

@Test func springReverbHasTail() {
    var input = [Float](repeating: 0, count: 48000)
    input[0] = 1
    let s = SpringReverb()
    s.mix = 1
    let out = run(prepared(s), input)
    #expect(rms(out[9600..<19200]) > 1e-4)
    #expect(out.allSatisfy { $0.isFinite })
}

@Test func ampToneKnobsShapeResponse() {
    let base = { () -> Amp in let a = Amp(); a.gain = 0; a.reverb = 0; return a }
    let lowFlat = toneGain(base(), freq: 100)
    let boosted = base()
    boosted.bass = 1
    #expect(toneGain(boosted, freq: 100) > lowFlat * 2)

    let highFlat = toneGain(base(), freq: 6000)
    let bright = base()
    bright.treble = 1
    #expect(toneGain(bright, freq: 6000) > highFlat * 2)
}

@Test func ampGainAddsDistortion() {
    func thd(_ gain: Float) -> Double {
        let a = Amp()
        a.gain = gain
        a.reverb = 0
        let out = run(prepared(a), sine(freq: 220, amp: 0.2, count: 24000))
        let t = out[12000...]
        return (magnitude(t, freq: 440) + magnitude(t, freq: 660)) / magnitude(t, freq: 220)
    }
    #expect(thd(1) > thd(0) * 3)
}

@Test(arguments: Cabinet.models.indices.map { Float($0) })
func cabinetRollsOffHighs(model: Float) {
    let make = { () -> Cabinet in let c = Cabinet(); c.model = model; return c }
    let mid = toneGain(make(), freq: 1000)
    let fizz = toneGain(make(), freq: 12000)
    let sub = toneGain(make(), freq: 30)
    #expect(mid > 0.5)
    #expect(fizz < mid * 0.1)
    #expect(sub < mid * 0.3)
}

@Test func texasCabinetKeepsBodyAndPickAttack() throws {
    let cab = Cabinet()
    let model = try #require(Cabinet.models.firstIndex(of: "Texas"))
    cab.apply(["model": Float(model)])
    #expect(cab.param("model")?.display == "Texas")
    let upperMid = toneGain(cab, freq: 1600)
    #expect(toneGain(cab, freq: 320) > upperMid * 1.5)
    #expect(toneGain(cab, freq: 3300) > upperMid * 2)
}

@Test func openBackCabinetScoopsMidsAndRoundsPeaks() throws {
    let cab = Cabinet()
    cab.model = Float(try #require(Cabinet.models.firstIndex(of: "2x12")))
    let mid = toneGain(cab, freq: 1000)
    #expect(toneGain(cab, freq: 170) > mid * 2)
    #expect(toneGain(cab, freq: 3400) > mid * 3)
    let loud = run(prepared(cab), sine(freq: 3400, amp: 1, count: 12000))
    #expect(peakOf(loud) <= 1)
}

@Test func everyPedalKindHasParamsAndSurvivesSilenceAndLoud() {
    for kind in PedalKind.allCases {
        let p = kind.make()
        #expect(!p.params.isEmpty, "\(kind)")
        p.prepare(sampleRate: sr)
        let out = run(p, sine(freq: 330, amp: 1, count: 9600) + [Float](repeating: 0, count: 9600))
        #expect(out.allSatisfy { $0.isFinite }, "\(kind)")
        #expect(peakOf(out) < 4, "\(kind)")
    }
}

@Test func paramsRoundTripAndClamp() {
    let a = Amp()
    a.apply(["gain": 0.9, "bass": 2, "nope": 5])
    #expect(a.gain == 0.9)
    #expect(a.bass == 1)
    let v = a.values
    let b = Amp()
    b.apply(v)
    #expect(b.values == v)
    b.resetToDefaults()
    #expect(b.gain == 0.35)
    #expect(Cabinet().param("model")?.display == "4x10")
}
