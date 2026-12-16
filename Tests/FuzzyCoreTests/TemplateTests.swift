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
