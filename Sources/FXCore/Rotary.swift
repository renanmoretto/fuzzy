import Foundation

public final class Rotary: Pedal {
    public let name = "Rotary Speaker"
    public var enabled = true
    public var speed: Float = 0
    public var depth: Float = 0.7
    public var level: Float = 0.5

    public private(set) var hornHz: Double = Rotary.slowHorn
    public private(set) var drumHz: Double = Rotary.slowDrum

    static let slowHorn = 0.8
    static let slowDrum = 0.67
    static let fastHorn = 6.7
    static let fastDrum = 5.8
    private static let size = 4096
    private static let mask = Rotary.size - 1

    private var sampleRate: Double = 48000
    private var lp1 = Biquad(), lp2 = Biquad(), hp1 = Biquad(), hp2 = Biquad()
    private let hornLine = UnsafeMutablePointer<Float>.allocate(capacity: Rotary.size)
    private let drumLine = UnsafeMutablePointer<Float>.allocate(capacity: Rotary.size)
    private var pos = 0
    private var hornPhase: Double = 0
    private var drumPhase: Double = 0.25
    private var hornInertia: Double = 0
    private var drumInertia: Double = 0

    public init() {
        hornLine.initialize(repeating: 0, count: Rotary.size)
        drumLine.initialize(repeating: 0, count: Rotary.size)
    }

    deinit {
        hornLine.deallocate()
        drumLine.deallocate()
    }

    public var params: [Param] {
        [Param(self, \.speed, "speed", "Speed", 0...1, 0, .choice(["Slow", "Fast"])),
         Param(self, \.depth, "depth", "Depth", 0...1, 0.7),
         Param(self, \.level, "level", "Level", 0...1, 0.5)]
    }

    private var fast: Bool { speed >= 0.5 }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        lp1.lowpass(800, sampleRate: sampleRate)
        lp2.lowpass(800, sampleRate: sampleRate)
        hp1.highpass(800, sampleRate: sampleRate)
        hp2.highpass(800, sampleRate: sampleRate)
        lp1.reset(); lp2.reset(); hp1.reset(); hp2.reset()
        hornLine.update(repeating: 0, count: Rotary.size)
        drumLine.update(repeating: 0, count: Rotary.size)
        pos = 0
        hornPhase = 0
        drumPhase = 0.25
        hornInertia = Double(onePoleCoef(cutoff: 1 / (2 * Double.pi * 0.6), sampleRate: sampleRate))
        drumInertia = Double(onePoleCoef(cutoff: 1 / (2 * Double.pi * 2.5), sampleRate: sampleRate))
        hornHz = fast ? Rotary.fastHorn : Rotary.slowHorn
        drumHz = fast ? Rotary.fastDrum : Rotary.slowDrum
    }

    @inline(__always)
    private func read(_ line: UnsafeMutablePointer<Float>, _ delay: Double) -> Float {
        let p = Double(pos) - delay
        let i = Int(floor(p))
        let frac = Float(p - Double(i))
        let a = line[i & Rotary.mask]
        let b = line[(i + 1) & Rotary.mask]
        return a + (b - a) * frac
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let hornTarget = fast ? Rotary.fastHorn : Rotary.slowHorn
        let drumTarget = fast ? Rotary.fastDrum : Rotary.slowDrum
        let d = Double(depth)
        let msToSamples = sampleRate * 0.001
        let hornBase = 1.5 * msToSamples
        let hornSwing = 0.35 * d * msToSamples
        let drumBase = 1.5 * msToSamples
        let drumSwing = 0.12 * d * msToSamples
        let hornAM = Float(0.45 * d)
        let drumAM = Float(0.3 * d)
        let out = level * 2
        let twoPi = 2 * Double.pi
        for i in 0..<count {
            let x = buffer[i]
            hornLine[pos] = hp2.process(hp1.process(x))
            drumLine[pos] = lp2.process(lp1.process(x))

            hornHz += hornInertia * (hornTarget - hornHz)
            drumHz += drumInertia * (drumTarget - drumHz)
            hornPhase += hornHz / sampleRate
            if hornPhase >= 1 { hornPhase -= 1 }
            drumPhase += drumHz / sampleRate
            if drumPhase >= 1 { drumPhase -= 1 }

            let hc = cos(twoPi * hornPhase)
            let dc = cos(twoPi * drumPhase)
            let front = read(hornLine, hornBase - hornSwing * hc) * (1 + hornAM * Float(hc))
            let drum = read(drumLine, drumBase - drumSwing * dc) * (1 + drumAM * Float(dc))

            buffer[i] = (front + drum) * out
            pos = (pos + 1) & Rotary.mask
        }
    }
}
