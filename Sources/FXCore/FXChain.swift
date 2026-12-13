import Foundation

public final class FXChain {
    public let gate = NoiseGate()
    public let drive = Overdrive()
    public let delay = Delay()
    public let reverb = Reverb()
    public let volume = Volume()
    public var bypass = false

    public private(set) var sampleRate: Double = 0

    public init() {}

    public var effects: [Effect] { [gate, drive, delay, reverb, volume] }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        gate.prepare(sampleRate: sampleRate)
        drive.prepare(sampleRate: sampleRate)
        delay.prepare(sampleRate: sampleRate)
        reverb.prepare(sampleRate: sampleRate)
        volume.prepare(sampleRate: sampleRate)
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        if bypass { return }
        if gate.enabled { gate.process(buffer, count: count) }
        if drive.enabled { drive.process(buffer, count: count) }
        if delay.enabled { delay.process(buffer, count: count) }
        if reverb.enabled { reverb.process(buffer, count: count) }
        if volume.enabled { volume.process(buffer, count: count) }
        for i in 0..<count {
            let x = buffer[i]
            buffer[i] = x.isFinite ? min(max(x, -1), 1) : 0
        }
    }
}
