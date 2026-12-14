import Foundation

public final class NoiseGate: Effect {
    public let name = "Noise Gate"
    public var enabled = true
    public var thresholdDB: Float = -60

    private var env: Float = 0
    private var gain: Float = 0
    private var attackCoef: Float = 0
    private var releaseCoef: Float = 0
    private var openCoef: Float = 0
    private var closeCoef: Float = 0

    public init() {}

    public func prepare(sampleRate: Double) {
        attackCoef = timeCoef(ms: 1, sampleRate: sampleRate)
        releaseCoef = timeCoef(ms: 30, sampleRate: sampleRate)
        openCoef = timeCoef(ms: 1, sampleRate: sampleRate)
        closeCoef = timeCoef(ms: 60, sampleRate: sampleRate)
        env = 0
        gain = 0
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let threshold = dbToGain(thresholdDB)
        for i in 0..<count {
            let x = buffer[i]
            let a = abs(x)
            let ec = a > env ? attackCoef : releaseCoef
            env = ec * env + (1 - ec) * a
            let target: Float = env > threshold ? 1 : 0
            let gc = target > gain ? openCoef : closeCoef
            gain = gc * gain + (1 - gc) * target
            buffer[i] = x * gain
        }
    }
}
