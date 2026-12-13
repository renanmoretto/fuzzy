import Foundation

public protocol Effect: AnyObject {
    var name: String { get }
    var enabled: Bool { get set }
    func prepare(sampleRate: Double)
    func process(_ buffer: UnsafeMutablePointer<Float>, count: Int)
}

@inline(__always)
func onePoleCoef(cutoff: Double, sampleRate: Double) -> Float {
    Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
}

@inline(__always)
func timeCoef(ms: Double, sampleRate: Double) -> Float {
    Float(exp(-1 / (ms * 0.001 * sampleRate)))
}

@inline(__always)
public func dbToGain(_ db: Float) -> Float {
    powf(10, db / 20)
}

public func peak(_ buffer: UnsafePointer<Float>, count: Int) -> Float {
    var p: Float = 0
    for i in 0..<count {
        let a = abs(buffer[i])
        if a > p { p = a }
    }
    return p
}
