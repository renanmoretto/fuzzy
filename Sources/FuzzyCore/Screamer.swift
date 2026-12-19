import Foundation

public final class Screamer: Pedal {
    public let name = "Green Screamer"
    public var enabled = true
    public var drive: Float = 0.3
    public var tone: Float = 0.5
    public var mix: Float = 1
    public var level: Float = 0.6

    private var sampleRate: Double = 48000
    private var clipHP = Biquad()
    private var inHP = Biquad()
    private var lp: Float = 0

    public init() {}

    public var params: [Param] {
        [Param(self, \.drive, "drive", "Drive", 0...1, 0.3),
         Param(self, \.tone, "tone", "Tone", 0...1, 0.5),
         Param(self, \.mix, "mix", "Mix", 0...1, 1),
         Param(self, \.level, "level", "Level", 0...1, 0.6)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        inHP.highpass(40, sampleRate: sampleRate)
        clipHP.highpass(720, q: 0.6, sampleRate: sampleRate)
        inHP.reset()
        clipHP.reset()
        lp = 0
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let gain = 10 + drive * drive * 110
        let lpCoef = onePoleCoef(cutoff: 700 * pow(10, Double(tone)), sampleRate: sampleRate)
        let out = level * 2
        let wet = mix
        for i in 0..<count {
            let x = inHP.process(buffer[i])
            let h = clipHP.process(x) * gain
            let clipped = h / (1 + abs(h)) * 0.5
            let y = x + clipped
            lp += lpCoef * (y - lp)
            buffer[i] = (buffer[i] * (1 - wet) + lp * wet) * out
        }
    }
}
