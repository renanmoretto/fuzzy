import Foundation

public final class Vibe: Pedal {
    public let name = "Vibe"
    public var enabled = true
    public var speed: Float = 2.5
    public var intensity: Float = 0.7
    public var mode: Float = 0
    public var level: Float = 0.5

    private static let stageBase: [Double] = [90, 260, 900, 2400]
    private static let controlRate = 8

    private var sampleRate: Double = 48000
    private var phase: Double = 0
    private var coefs = [Float](repeating: 0, count: 4)
    private var state = [Float](repeating: 0, count: 4)
    private var counter = 0
    private var lamp: Double = 0

    public init() {}

    public var params: [Param] {
        [Param(self, \.speed, "speed", "Speed", 0.3...10, 2.5, .hz),
         Param(self, \.intensity, "intensity", "Intensity", 0...1, 0.7),
         Param(self, \.mode, "mode", "Mode", 0...1, 0, .choice(["Chorus", "Vibrato"])),
         Param(self, \.level, "level", "Level", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        phase = 0
        counter = 0
        lamp = 0
        for i in 0..<4 { state[i] = 0 }
        updateCoefs()
    }

    private func updateCoefs() {
        let s = sin(2 * Double.pi * phase)
        let target = pow(0.5 + 0.5 * s, 1.6)
        lamp += (target - lamp) * 0.25
        let sweep = 1 + Double(intensity) * 5 * lamp
        for i in 0..<4 {
            let fc = min(Vibe.stageBase[i] * sweep, sampleRate * 0.45)
            let t = tan(Double.pi * fc / sampleRate)
            coefs[i] = Float((t - 1) / (t + 1))
        }
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let inc = Double(speed) / sampleRate
        let vibrato = mode >= 0.5
        let gain = level * 2
        for i in 0..<count {
            if counter == 0 { updateCoefs() }
            counter = (counter + 1) % Vibe.controlRate
            phase += inc
            if phase >= 1 { phase -= 1 }
            let x = buffer[i]
            var y = x
            for s in 0..<4 {
                let a = coefs[s]
                let o = a * y + state[s]
                state[s] = y - a * o
                y = o
            }
            buffer[i] = (vibrato ? y : 0.5 * (x + y)) * gain
        }
    }
}
