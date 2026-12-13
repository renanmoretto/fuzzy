import Foundation

public final class Amp: Pedal {
    public let name = "Blackface Amp"
    public var enabled = true
    public var gain: Float = 0.35
    public var bass: Float = 0.5
    public var mid: Float = 0.5
    public var treble: Float = 0.6
    public var reverb: Float = 0.25
    public var master: Float = 0.5

    public let spring = SpringReverb()

    private var sampleRate: Double = 48000
    private var inHP = Biquad()
    private var bassF = Biquad()
    private var midF = Biquad()
    private var trebleF = Biquad()
    private var toneKey: (Float, Float, Float) = (-1, -1, -1)

    public init() {}

    public var params: [Param] {
        [Param(self, \.gain, "gain", "Gain", 0...1, 0.35),
         Param(self, \.bass, "bass", "Bass", 0...1, 0.5),
         Param(self, \.mid, "mid", "Mid", 0...1, 0.5),
         Param(self, \.treble, "treble", "Treble", 0...1, 0.6),
         Param(self, \.reverb, "reverb", "Reverb", 0...1, 0.25),
         Param(self, \.master, "master", "Master", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        inHP.highpass(70, sampleRate: sampleRate)
        inHP.reset()
        bassF.reset()
        midF.reset()
        trebleF.reset()
        toneKey = (-1, -1, -1)
        updateTone()
        spring.prepare(sampleRate: sampleRate)
    }

    private func updateTone() {
        guard toneKey != (bass, mid, treble) else { return }
        toneKey = (bass, mid, treble)
        bassF.lowShelf(120, gainDB: Double(bass - 0.5) * 24, sampleRate: sampleRate)
        midF.peaking(500, q: 0.8, gainDB: Double(mid - 1) * 12, sampleRate: sampleRate)
        trebleF.highShelf(2800, gainDB: Double(treble - 0.5) * 24, sampleRate: sampleRate)
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        updateTone()
        let pre = dbToGain(4 + gain * 36)
        let bias: Float = 0.12
        let rest = tanhf(bias)
        let norm = 1 / max(1, pre * 0.35)
        for i in 0..<count {
            var x = inHP.process(buffer[i])
            x = trebleF.process(midF.process(bassF.process(x)))
            let v = x * pre + bias
            let s = v > 0 ? tanhf(v) : tanhf(v * 0.85) / 0.85
            buffer[i] = (s - rest) * norm
        }
        if reverb > 0.001 {
            spring.mix = reverb
            spring.process(buffer, count: count)
        }
        let out = master * 2
        for i in 0..<count {
            buffer[i] = tanhf(buffer[i] * 1.3) / 1.3 * out
        }
    }
}
