import Foundation

public final class AutoWah: Pedal {
    public let name = "Envelope Wah"
    public var enabled = true
    public var sensitivity: Float = 0.6
    public var resonance: Float = 0.6
    public var level: Float = 0.5

    public static let minFreq: Double = 350
    public static let maxFreq: Double = 2500

    public private(set) var cutoff: Double = AutoWah.minFreq

    private var sampleRate: Double = 48000
    private var env: Float = 0
    private var attack: Float = 0
    private var release: Float = 0
    private var ic1: Float = 0
    private var ic2: Float = 0
    private var smoothPos: Float = 0
    private var smooth: Float = 0

    public init() {}

    public var params: [Param] {
        [Param(self, \.sensitivity, "sensitivity", "Sens", 0...1, 0.6),
         Param(self, \.resonance, "resonance", "Peak", 0...1, 0.6),
         Param(self, \.level, "level", "Level", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        attack = timeCoef(ms: 4, sampleRate: sampleRate)
        release = timeCoef(ms: 140, sampleRate: sampleRate)
        smooth = timeCoef(ms: 3, sampleRate: sampleRate)
        env = 0
        ic1 = 0
        ic2 = 0
        smoothPos = 0
        cutoff = AutoWah.minFreq
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let sens = dbToGain(sensitivity * 40) * 0.5
        let k = 1 / (1.5 + resonance * 8.5)
        let gain = level * 2
        let ratio = AutoWah.maxFreq / AutoWah.minFreq
        for i in 0..<count {
            let x = buffer[i]
            let a = abs(x)
            let c = a > env ? attack : release
            env = c * env + (1 - c) * a
            let pos = min(env * sens, 1)
            smoothPos = smooth * smoothPos + (1 - smooth) * pos
            let fc = AutoWah.minFreq * pow(ratio, Double(smoothPos))
            let g = Float(tan(Double.pi * fc / sampleRate))
            let a1 = 1 / (1 + g * (g + k))
            let v1 = a1 * (ic1 + g * (x - ic2))
            let v2 = ic2 + g * v1
            ic1 = 2 * v1 - ic1
            ic2 = 2 * v2 - ic2
            let bp = v1
            buffer[i] = (bp * 2 + v2 * 0.3) * gain
            if i == count - 1 { cutoff = fc }
        }
    }
}
