import Testing
import Darwin
@testable import FuzzyCore

private func render(_ preset: Preset, _ input: [Float]) -> [Float] {
    var x = input
    for setting in preset.pedals.filter(\.enabled) + [preset.amp, preset.cabinet] {
        x = run(prepared(setting.makePedal()), x)
    }
    return x
}

@Test func builtInTemplatesUseRealKnobsAndUniqueIDs() {
    let all = Templates.builtIn
    #expect(all.contains { $0.id == Templates.srvID })
    #expect(all.contains { $0.id == Templates.littleWingID })
    #expect(all.allSatisfy { $0.builtIn })
    #expect(Set(all.map(\.id)).count == all.count)
    for preset in all {
        for setting in preset.pedals + [preset.amp, preset.cabinet] {
            let keys = Set(setting.kind.make().params.map(\.key))
            for key in setting.values.keys {
                #expect(keys.contains(key), "\(preset.name): \(setting.kind) has no knob '\(key)'")
            }
        }
    }
}

@Test func littleWingIsCloseInLoudnessToSRV() {
    var pluck = sine(freq: 196, amp: 0.3, count: 96000)
    for i in pluck.indices { pluck[i] *= Float(exp(-Double(i) / sr / 1.5)) }
    let srv = rms(render(Templates.srv, pluck))
    let wing = rms(render(Templates.littleWing, pluck))
    let diff = 20 * log10(wing / srv)
    #expect(abs(diff) < 4, "Little Wing is \(diff) dB vs SRV")
}

@Test func srvLittleWingCleansUpAndBreaksUpWithInputLevel() throws {
    let preset = try #require(Templates.builtIn.first { $0.name == "SRV — Little Wing" })
    func response(_ level: Float) -> (fundamental: Double, third: Double) {
        let out = render(preset, sine(freq: 196, amp: level, count: 24000))
        let tail = out[12000...]
        let fundamental = magnitude(tail, freq: 196)
        return (fundamental, magnitude(tail, freq: 588) / fundamental)
    }

    let soft = response(0.05)
    let hard = response(0.3)
    #expect(soft.third < 0.015)
    #expect(hard.third > 0.06)
    #expect(hard.fundamental > soft.fundamental * 3)
}

@Test func srvLittleWingHasOptionalSoloBoostWithHeadroom() throws {
    var preset = try #require(Templates.builtIn.first { $0.name == "SRV — Little Wing" })
    let boost = try #require(preset.pedals.firstIndex { $0.kind == .overdrive })
    #expect(!preset.pedals[boost].enabled)

    var pluck = sine(freq: 440, amp: 0.3, count: 48000)
    for i in pluck.indices { pluck[i] *= Float(exp(-Double(i) / sr / 0.5)) }
    let normal = render(preset, pluck)
    preset.pedals[boost].enabled = true
    let solo = render(preset, pluck)
    #expect(rms(solo[24000...]) > rms(normal[24000...]) * 1.4)
    #expect(peakOf(solo) < 1)
}

@Test func texasGlassBreaksUpWithPickingAndKeepsHeadroom() throws {
    let preset = try #require(Templates.builtIn.first { $0.name == "Fender — Texas Glass" })
    let rig = Rig(chain: FXChain())
    rig.load(preset)
    #expect(rig.amp.param("voice")?.display == "Super Reverb")
    #expect(rig.cabinet.param("model")?.display == "2x12")
    let mix = try #require(rig.slots.first { $0.kind == .screamer }?.pedal.param("mix")?.value)
    #expect(mix > 0 && mix < 1)

    func third(_ level: Float) -> Double {
        let out = render(preset, sine(freq: 200, amp: level, count: 24000))
        let tail = out[12000...]
        return magnitude(tail, freq: 600) / magnitude(tail, freq: 200)
    }
    #expect(third(0.015) < 0.04)
    #expect(third(0.2) > 0.08)
    let chord = [110.0, 165, 220, 277, 330, 440].map { sine(freq: $0, amp: 0.14, count: 12000) }
    let input = (0..<12000).map { i in chord.reduce(Float(0)) { $0 + $1[i] } }
    #expect(peakOf(render(preset, input)) < 0.95)
}

@Test func superReverbPresetHasBrightAttackAndLongSpringTail() throws {
    let preset = try #require(Templates.builtIn.first { $0.name == "Fender — Super Reverb" })
    let rig = Rig(chain: FXChain())
    rig.load(preset)
    #expect(rig.amp.param("voice")?.display == "Super Reverb")
    #expect(rig.cabinet.param("model")?.display == "4x10")

    func response(_ freq: Double) -> Double {
        let out = render(preset, sine(freq: freq, amp: 0.02, count: 12000))
        // Measure the direct signal before the spring return arrives.
        return magnitude(out[480..<1440], freq: freq)
    }
    let mid = response(1200)
    #expect(response(2200) > 2 * mid)
    #expect(response(3350) > 2 * mid)

    let chord = [156.0, 234, 312, 370, 466, 624].map { sine(freq: $0, amp: 0.06, count: 12000) }
    let input = (0..<12000).map { i in chord.reduce(Float(0)) { $0 + $1[i] } }
    let out = render(preset, input + [Float](repeating: 0, count: 96000))
    let direct = rms(out[..<12000])
    let tail = rms(out[55200..<60000])
    #expect(tail > direct * 0.01 && tail < direct * 0.05)
    #expect(rms(out[103200...]) < tail * 0.2)
    #expect(peakOf(out) < 1)
}
