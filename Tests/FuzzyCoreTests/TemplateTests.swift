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
