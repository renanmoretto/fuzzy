import Testing
@testable import FuzzyCore

@Test func micOffIsTransparentAndClearsReflections() {
    let mic = CabinetMic()
    mic.prepare(sampleRate: sr)
    var impulse = [Float](repeating: 0, count: 64)
    impulse[0] = 1
    mic.model = 1
    mic.process(&impulse, count: 64)
    mic.model = 0
    let input = sine(freq: 300, amp: 0.5, count: 64)
    var out = input
    mic.process(&out, count: 64)
    #expect(out == input)
    mic.model = 1
    var silence = [Float](repeating: 0, count: 2400)
    mic.process(&silence, count: 2400)
    #expect(peakOf(silence) == 0)
}

@Test(arguments: [44100.0, 48000.0, 96000.0])
func micDistanceAddsEarlyReflectionsWithoutDelayingAttack(rate: Double) {
    func response(_ distance: Float) -> [Float] {
        let mic = CabinetMic()
        mic.distance = distance
        mic.model = 1
        mic.prepare(sampleRate: rate)
        let count = Int(rate * 0.05)
        var x = [Float](repeating: 0, count: count)
        x[0] = 1
        mic.process(&x, count: count)
        return x
    }
    let near = response(0)
    let far = response(1)
    let reflections = Int(rate * 0.005)..<Int(rate * 0.025)
    #expect(abs(far[0]) > 0.1)
    #expect(rms(far[reflections]) > 4 * rms(near[reflections]))
    #expect(peakOf(far[Int(rate * 0.04)...]) < 1e-5)
}

@Test func micPositionAndTypeShapePickAttack() {
    func gain(_ model: Float, _ position: Float) -> Double {
        let cab = Cabinet()
        cab.apply(["mic": model, "position": position, "distance": 0])
        return toneGain(cab, freq: 3900)
    }
    #expect(gain(1, 0) > gain(1, 1) * 2)
    #expect(gain(1, 0) > gain(2, 0) * 1.5)
}
