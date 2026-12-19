import Foundation

final class DelayLine {
    let buf: UnsafeMutablePointer<Float>
    let size: Int
    var index = 0
    var store: Float = 0

    init(size: Int) {
        self.size = max(size, 1)
        buf = .allocate(capacity: self.size)
        buf.initialize(repeating: 0, count: self.size)
    }

    deinit { buf.deallocate() }

    func reset() {
        buf.update(repeating: 0, count: size)
        index = 0
        store = 0
    }

    @inline(__always)
    func comb(_ x: Float, feedback: Float, damp: Float) -> Float {
        let out = buf[index]
        store = out * (1 - damp) + store * damp
        buf[index] = x + store * feedback
        index += 1
        if index == size { index = 0 }
        return out
    }

    @inline(__always)
    func allpass(_ x: Float) -> Float {
        let b = buf[index]
        buf[index] = x + b * 0.5
        index += 1
        if index == size { index = 0 }
        return b - x
    }
}

public final class Reverb: Effect {
    public let name = "Reverb"
    public var enabled = true
    public var size: Float = 0.6
    public var damp: Float = 0.4
    public var mix: Float = 0.25

    private static let combTuning = [1116, 1188, 1277, 1356]
    private static let allpassTuning = [556, 441]

    private var combs: [DelayLine] = []
    private var allpasses: [DelayLine] = []

    public init() {}

    public func prepare(sampleRate: Double) {
        let scale = sampleRate / 44100
        combs = Reverb.combTuning.map { DelayLine(size: Int(Double($0) * scale)) }
        allpasses = Reverb.allpassTuning.map { DelayLine(size: Int(Double($0) * scale)) }
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        guard combs.count == 4, allpasses.count == 2 else { return }
        let c0 = combs[0], c1 = combs[1], c2 = combs[2], c3 = combs[3]
        let a0 = allpasses[0], a1 = allpasses[1]
        let fb = 0.7 + size * 0.28
        let dp = damp * 0.4
        let m = mix
        for i in 0..<count {
            let x = buffer[i]
            let input = x * 0.03
            var wet = c0.comb(input, feedback: fb, damp: dp)
            wet += c1.comb(input, feedback: fb, damp: dp)
            wet += c2.comb(input, feedback: fb, damp: dp)
            wet += c3.comb(input, feedback: fb, damp: dp)
            wet = a0.allpass(wet)
            wet = a1.allpass(wet)
            buffer[i] = x * (1 - m) + wet * m * 3
        }
    }
}
