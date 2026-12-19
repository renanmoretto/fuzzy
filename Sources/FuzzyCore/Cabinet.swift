import Foundation

public final class Cabinet: Pedal {
    public let name = "Cabinet"
    public var enabled = true
    public var model: Float = 0
    public var level: Float = 0.5

    public static let models = ["4x10", "4x12", "Texas", "2x12"]
    private let mic = CabinetMic()

    private var sampleRate: Double = 48000
    private var hp = Biquad()
    private var thump = Biquad()
    private var boxy = Biquad()
    private var presence = Biquad()
    private var lp1 = Biquad()
    private var lp2 = Biquad()
    private var lp3 = Biquad()
    private var configured = -1

    public init() {}

    public var params: [Param] { cabinetParams + micParams }
    public var micParams: [Param] { mic.params }

    public var cabinetParams: [Param] {
        [Param(self, \.model, "model", "Model", 0...Float(Cabinet.models.count - 1), 0, .choice(Cabinet.models)),
         Param(self, \.level, "level", "Level", 0...1, 0.5)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        configured = -1
        configure()
        mic.prepare(sampleRate: sampleRate)
        hp.reset(); thump.reset(); boxy.reset(); presence.reset(); lp1.reset(); lp2.reset()
    }

    private func configure() {
        let m = Int(model.rounded())
        guard m != configured else { return }
        configured = m
        let sr = sampleRate
        lp3.reset()
        if m == 0 {
            hp.highpass(75, q: 0.8, sampleRate: sr)
            thump.peaking(115, q: 1.3, gainDB: 3, sampleRate: sr)
            boxy.peaking(450, q: 1.0, gainDB: -3, sampleRate: sr)
            presence.peaking(1900, q: 1.2, gainDB: 3.5, sampleRate: sr)
            lp1.lowpass(5600, q: 0.7, sampleRate: sr)
            lp2.lowpass(6200, q: 0.9, sampleRate: sr)
        } else if m == 2 {
            hp.highpass(90, q: 0.75, sampleRate: sr)
            thump.peaking(320, q: 0.75, gainDB: 2, sampleRate: sr)
            boxy.peaking(1650, q: 1.0, gainDB: -4.5, sampleRate: sr)
            presence.peaking(3300, q: 1.6, gainDB: 4.5, sampleRate: sr)
            lp1.lowpass(5400, q: 0.7, sampleRate: sr)
            lp2.lowpass(6000, q: 1.0, sampleRate: sr)
        } else if m == 3 {
            hp.highpass(110, q: 0.87, sampleRate: sr)
            thump.peaking(168, q: 1.02, gainDB: 6.5, sampleRate: sr)
            boxy.peaking(1020, q: 0.82, gainDB: -5, sampleRate: sr)
            presence.highShelf(2850, gainDB: 9, sampleRate: sr)
            lp1.lowpass(5450, q: 0.56, sampleRate: sr)
            lp2.lowpass(5800, q: 0.80, sampleRate: sr)
            lp3.lowpass(5650, q: 1.58, sampleRate: sr)
        } else {
            hp.highpass(70, q: 0.9, sampleRate: sr)
            thump.peaking(100, q: 1.5, gainDB: 4.5, sampleRate: sr)
            boxy.peaking(620, q: 1.0, gainDB: -4, sampleRate: sr)
            presence.peaking(2600, q: 1.5, gainDB: 4, sampleRate: sr)
            lp1.lowpass(4600, q: 0.7, sampleRate: sr)
            lp2.lowpass(5200, q: 0.9, sampleRate: sr)
        }
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        configure()
        let out = level * 2
        for i in 0..<count {
            var x = hp.process(buffer[i])
            x = thump.process(x)
            x = boxy.process(x)
            x = presence.process(x)
            x = lp2.process(lp1.process(x))
            if configured == 3 {
                x = lp3.process(x)
                if abs(x) > 0.6 {
                    x = copysignf(0.6 + 0.4 * tanhf((abs(x) - 0.6) / 0.4), x)
                }
            }
            buffer[i] = x * out
        }
        mic.process(buffer, count: count)
    }
}
