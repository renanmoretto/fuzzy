import Foundation

public final class Fuzz: Pedal {
    public let name = "Germanium Fuzz"
    public var enabled = true
    public var fuzz: Float = 0.7
    public var volume: Float = 0.5

    private var sampleRate: Double = 48000
    private var inHP = Biquad()
    private var dcBlock = Biquad()
    private var lp = Biquad()
    private var env: Float = 0
    private var attack: Float = 0
    private var release: Float = 0

    public init() {}

    public var params: [Param] {
        [Param(self, \.fuzz, "fuzz", "Fuzz", 0...1, 0.7),
         Param(self, \.volume, "volume", "Volume", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        inHP.highpass(80, sampleRate: sampleRate)
        dcBlock.highpass(25, sampleRate: sampleRate)
        lp.lowpass(5500, sampleRate: sampleRate)
        attack = timeCoef(ms: 2, sampleRate: sampleRate)
        release = timeCoef(ms: 60, sampleRate: sampleRate)
        env = 0
        inHP.reset()
        dcBlock.reset()
        lp.reset()
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let gain = dbToGain(12 + fuzz * 36)
        let out = volume * 1.6
        for i in 0..<count {
            let x = inHP.process(buffer[i])
            let a = abs(x)
            let c = a > env ? attack : release
            env = c * env + (1 - c) * a
            let v = (x + env * 0.15) * gain
            let shaped = v > 0 ? tanhf(v) : tanhf(v * 0.45) * 0.8
            let y = dcBlock.process(shaped)
            buffer[i] = lp.process(y) * out
        }
    }
}
