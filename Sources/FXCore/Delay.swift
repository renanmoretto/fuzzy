import Foundation

public final class Delay: Effect {
    public let name = "Delay"
    public var enabled = false
    public var timeMs: Float = 350
    public var feedback: Float = 0.35
    public var mix: Float = 0.3

    public static let maxSeconds: Double = 2

    private var sampleRate: Double = 48000
    private var buf: UnsafeMutablePointer<Float>?
    private var size = 0
    private var writeIndex = 0

    public init() {}

    deinit { buf?.deallocate() }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        buf?.deallocate()
        size = Int(sampleRate * Delay.maxSeconds) + 1
        let b = UnsafeMutablePointer<Float>.allocate(capacity: size)
        b.initialize(repeating: 0, count: size)
        buf = b
        writeIndex = 0
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        guard let b = buf else { return }
        let d = min(max(Int(Double(timeMs) * 0.001 * sampleRate), 1), size - 1)
        let fb = min(feedback, 0.95)
        let m = mix
        for i in 0..<count {
            var r = writeIndex - d
            if r < 0 { r += size }
            let delayed = b[r]
            let x = buffer[i]
            b[writeIndex] = x + delayed * fb
            buffer[i] = x + delayed * m
            writeIndex += 1
            if writeIndex == size { writeIndex = 0 }
        }
    }
}
