import Foundation

public final class SpringReverb: Pedal {
    public let name = "Spring Reverb"
    public var enabled = true
    public var mix: Float = 0.3
    public var decay: Float = 0.5
    public var tone: Float = 0.5

    private static let stages = 10
    private static let dispersion: Float = -0.62

    private var sampleRate: Double = 48000
    private var inHP = Biquad()
    private var disp = [Float](repeating: 0, count: SpringReverb.stages)
    private var combA = DelayLine(size: 1)
    private var combB = DelayLine(size: 1)
    private var extraLines: (DelayLine, DelayLine)?
    private var diffA = DelayLine(size: 1)
    private var diffB = DelayLine(size: 1)
    private var lp: Float = 0

    public init() {}

    public var params: [Param] {
        [Param(self, \.mix, "mix", "Mix", 0...1, 0.3),
         Param(self, \.decay, "decay", "Decay", 0...1, 0.5),
         Param(self, \.tone, "tone", "Tone", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        prepare(sampleRate: sampleRate, longTank: false)
    }

    func reset() {
        inHP.reset()
        for i in disp.indices { disp[i] = 0 }
        combA.reset(); combB.reset()
        extraLines?.0.reset(); extraLines?.1.reset()
        diffA.reset(); diffB.reset()
        lp = 0
    }

    func prepare(sampleRate: Double, longTank: Bool) {
        self.sampleRate = sampleRate
        inHP.highpass(250, sampleRate: sampleRate)
        inHP.reset()
        for i in 0..<disp.count { disp[i] = 0 }
        combA = DelayLine(size: Int(0.0371 * sampleRate))
        combB = DelayLine(size: Int(0.0433 * sampleRate))
        extraLines = longTank ? (DelayLine(size: Int(0.0317 * sampleRate)),
                                 DelayLine(size: Int(0.0487 * sampleRate))) : nil
        diffA = DelayLine(size: Int(0.0071 * sampleRate))
        diffB = DelayLine(size: Int(0.0113 * sampleRate))
        lp = 0
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let fb = 0.6 + decay * 0.32
        let damp: Float = 0.35
        let lpCoef = onePoleCoef(cutoff: 1500 * pow(4, Double(tone)), sampleRate: sampleRate)
        let wetGain = mix * 1.4
        let a = SpringReverb.dispersion
        for i in 0..<count {
            let x = buffer[i]
            var s = inHP.process(x) * 0.5
            for k in 0..<SpringReverb.stages {
                let o = a * s + disp[k]
                disp[k] = s - a * o
                s = o
            }
            var wet: Float
            if let (c, d) = extraLines {
                // Mix the four returns with a normalized Hadamard matrix. This spreads
                // the longer decay across the strings instead of reinforcing two pitches.
                let a0 = combA.store, b0 = combB.store, c0 = c.store, d0 = d.store
                let g = 0.5 * fb
                let input = s * 0.7071
                let r1 = combA.comb(input + g * (a0 + b0 + c0 + d0), feedback: 0, damp: damp)
                let r2 = combB.comb(input + g * (a0 - b0 + c0 - d0), feedback: 0, damp: damp)
                let r3 = c.comb(input + g * (a0 + b0 - c0 - d0), feedback: 0, damp: damp)
                let r4 = d.comb(input + g * (a0 - b0 - c0 + d0), feedback: 0, damp: damp)
                wet = r1 - r2 + r3 - r4
            } else {
                wet = combA.comb(s, feedback: fb, damp: damp) + combB.comb(s, feedback: fb, damp: damp)
            }
            wet = diffB.allpass(diffA.allpass(wet))
            lp += lpCoef * (wet - lp)
            buffer[i] = x + lp * wetGain
        }
    }
}
