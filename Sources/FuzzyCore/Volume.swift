import Foundation

public final class Volume: Effect {
    public let name = "Volume"
    public var enabled = true
    public var db: Float = 0

    private var gain: Float = 1
    private var smooth: Float = 0

    public init() {}

    public func prepare(sampleRate: Double) {
        smooth = timeCoef(ms: 20, sampleRate: sampleRate)
        gain = dbToGain(db)
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let target = dbToGain(db)
        for i in 0..<count {
            gain = smooth * gain + (1 - smooth) * target
            buffer[i] *= gain
        }
    }
}
