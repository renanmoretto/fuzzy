import Foundation

public final class Overdrive: Effect {
    public let name = "Overdrive"
    public var enabled = true
    public var drive: Float = 0.5
    public var tone: Float = 0.5
    public var level: Float = 0.5

    private var sampleRate: Double = 48000
    private var hpCoef: Float = 0
    private var hpState: Float = 0
    private var lpState: Float = 0

    public init() {}

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        hpCoef = onePoleCoef(cutoff: 100, sampleRate: sampleRate)
        hpState = 0
        lpState = 0
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let pre = dbToGain(drive * 45)
        let norm = 1 / tanhf(pre)
        let cutoff = 500 * pow(16, Double(tone))
        let lpCoef = onePoleCoef(cutoff: cutoff, sampleRate: sampleRate)
        let out = level
        for i in 0..<count {
            let x = buffer[i]
            hpState += hpCoef * (x - hpState)
            let hp = x - hpState
            let shaped = tanhf(hp * pre) * norm
            lpState += lpCoef * (shaped - lpState)
            buffer[i] = lpState * out
        }
    }
}
