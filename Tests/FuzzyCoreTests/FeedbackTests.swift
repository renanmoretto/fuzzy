import Testing
import Darwin
@testable import FuzzyCore

private func note(_ freq: Double, seconds: Double, then silence: Double = 0) -> [Float] {
    let n = Int(seconds * sr)
    var x = sine(freq: freq, amp: 0.3, count: n)
    for i in 0..<n { x[i] *= Float(exp(-Double(i) / sr / 6)) }
    return x + [Float](repeating: 0, count: Int(silence * sr))
}

private func window(_ x: [Float], _ from: Double, _ to: Double) -> ArraySlice<Float> {
    x[Int(from * sr)..<Int(to * sr)]
}

private func feedback(mode: Float) -> Feedback {
    let f = Feedback()
    f.mode = mode
    f.waitMs = 500
    f.riseMs = 1000
    f.level = 0.6
    f.prepare(sampleRate: sr)
    return f
}

@Test func heldNoteBloomsIntoOctaveAfterWait() {
    let fx = feedback(mode: 1)
    let out = run(fx, note(196, seconds: 4))
    let early = magnitude(window(out, 0.1, 0.4), freq: 392)
    let late = magnitude(window(out, 3, 4), freq: 392)
    #expect(early < 0.005)
    #expect(late > 0.1)
    #expect(late > magnitude(window(out, 3, 4), freq: 196))
    #expect(abs(fx.noteFrequency - 196) < 3)
    #expect(peakOf(out) < 1)
}

@Test func noteModeSustainsTheFundamental() {
    let input = note(146.83, seconds: 4)
    let out = run(feedback(mode: 0), input)
    #expect(magnitude(window(out, 3, 4), freq: 146.83) > magnitude(window(input, 3, 4), freq: 146.83) * 2)
}

@Test func shortNoteNeverBlooms() {
    let out = run(feedback(mode: 1), note(220, seconds: 0.3, then: 2))
    #expect(magnitude(window(out, 0, 2.3), freq: 440) < 0.005)
}

@Test func mutingStopsTheFeedback() {
    let fx = feedback(mode: 1)
    let out = run(fx, note(196, seconds: 3, then: 1))
    #expect(magnitude(window(out, 2.5, 3), freq: 392) > 0.1)
    #expect(rms(window(out, 3.4, 4)) < 0.001)
    #expect(fx.bloom == 0)
}

@Test func newNoteRestartsTheWait() {
    let out = run(feedback(mode: 1), note(196, seconds: 2.5) + note(261.63, seconds: 0.4))
    #expect(magnitude(window(out, 2.7, 2.9), freq: 392) < 0.02)
    #expect(magnitude(window(out, 2.7, 2.9), freq: 523.25) < 0.02)
}

@Test(arguments: [44100.0, 96000.0])
func tracksPitchAtOtherRates(rate: Double) {
    let fx = Feedback()
    fx.prepare(sampleRate: rate)
    var x = [Float](repeating: 0, count: Int(rate))
    for i in x.indices { x[i] = 0.3 * Float(sin(2 * Double.pi * 110 * Double(i) / rate)) }
    _ = run(fx, x)
    #expect(abs(fx.noteFrequency - 110) < 2)
}
