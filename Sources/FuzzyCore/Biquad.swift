import Foundation

public struct Biquad {
    var b0: Float = 1
    var b1: Float = 0
    var b2: Float = 0
    var a1: Float = 0
    var a2: Float = 0
    var z1: Float = 0
    var z2: Float = 0

    public init() {}

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    public mutating func reset() {
        z1 = 0
        z2 = 0
    }

    private mutating func set(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double) {
        self.b0 = Float(b0 / a0)
        self.b1 = Float(b1 / a0)
        self.b2 = Float(b2 / a0)
        self.a1 = Float(a1 / a0)
        self.a2 = Float(a2 / a0)
    }

    private static func w(_ f: Double, _ sr: Double) -> (cos: Double, alpha: (Double) -> Double) {
        let w0 = 2 * Double.pi * min(f, sr * 0.49) / sr
        return (cos(w0), { q in sin(w0) / (2 * q) })
    }

    public mutating func lowpass(_ f: Double, q: Double = 0.7071, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let a = al(q)
        set((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + a, -2 * c, 1 - a)
    }

    public mutating func highpass(_ f: Double, q: Double = 0.7071, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let a = al(q)
        set((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + a, -2 * c, 1 - a)
    }

    public mutating func bandpass(_ f: Double, q: Double, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let a = al(q)
        set(a, 0, -a, 1 + a, -2 * c, 1 - a)
    }

    public mutating func peaking(_ f: Double, q: Double, gainDB: Double, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let a = al(q)
        let A = pow(10, gainDB / 40)
        set(1 + a * A, -2 * c, 1 - a * A, 1 + a / A, -2 * c, 1 - a / A)
    }

    public mutating func lowShelf(_ f: Double, gainDB: Double, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let A = pow(10, gainDB / 40)
        let a = al(0.7071)
        let s = 2 * sqrt(A) * a
        set(A * ((A + 1) - (A - 1) * c + s), 2 * A * ((A - 1) - (A + 1) * c), A * ((A + 1) - (A - 1) * c - s),
            (A + 1) + (A - 1) * c + s, -2 * ((A - 1) + (A + 1) * c), (A + 1) + (A - 1) * c - s)
    }

    public mutating func highShelf(_ f: Double, gainDB: Double, sampleRate sr: Double) {
        let (c, al) = Biquad.w(f, sr)
        let A = pow(10, gainDB / 40)
        let a = al(0.7071)
        let s = 2 * sqrt(A) * a
        set(A * ((A + 1) + (A - 1) * c + s), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - s),
            (A + 1) - (A - 1) * c + s, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - s)
    }
}
