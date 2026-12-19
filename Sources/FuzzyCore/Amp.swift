import Foundation

public final class Amp: Pedal {
    public let name = "Amp"
    public var enabled = true
    public var voice: Float = 0
    public var gain: Float = 0.35
    public var bass: Float = 0.5
    public var mid: Float = 0.5
    public var treble: Float = 0.6
    public var reverb: Float = 0.25
    public var master: Float = 0.5

    public static let voices = ["Blackface", "Plexi", "Super Reverb"]

    public let spring = SpringReverb()
    private let longSpring = SpringReverb()
    private var sag: Float = 0
    private var sagAttack: Float = 0
    private var sagRelease: Float = 0

    private var sampleRate: Double = 48000
    private var inHP = Biquad()
    private var bright = Biquad()
    private var bassF = Biquad()
    private var midF = Biquad()
    private var trebleF = Biquad()
    private var presence = Biquad()
    private var interstage = Biquad()
    private var toneKey: (Float, Float, Float, Float) = (-1, -1, -1, -1)

    public init() {}

    public var params: [Param] {
        [Param(self, \.voice, "voice", "Voice", 0...Float(Amp.voices.count - 1), 0, .choice(Amp.voices)),
         Param(self, \.gain, "gain", "Gain", 0...1, 0.35),
         Param(self, \.bass, "bass", "Bass", 0...1, 0.5),
         Param(self, \.mid, "mid", "Mid", 0...1, 0.5),
         Param(self, \.treble, "treble", "Treble", 0...1, 0.6),
         Param(self, \.reverb, "reverb", "Reverb", 0...1, 0.25),
         Param(self, \.master, "master", "Master", 0...1, 0.5)]
    }

    private var isPlexi: Bool { voice >= 0.5 && voice < 1.5 }
    private var isSuper: Bool { voice >= 1.5 }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        toneKey = (-1, -1, -1, -1)
        updateTone()
        spring.prepare(sampleRate: sampleRate)
        longSpring.decay = 0.91
        longSpring.tone = 0.7
        longSpring.prepare(sampleRate: sampleRate, longTank: true)
        sagAttack = 1 - timeCoef(ms: 12, sampleRate: sampleRate)
        sagRelease = 1 - timeCoef(ms: 110, sampleRate: sampleRate)
    }

    private func updateTone() {
        guard toneKey != (voice, bass, mid, treble) else { return }
        if toneKey.0 != voice {
            sag = 0
            if toneKey.0 < 0 || (toneKey.0 >= 1.5) != isSuper {
                // Do not replay a frozen spring tail when switching back to a voice.
                if toneKey.0 >= 0 { (isSuper ? longSpring : spring).reset() }
                inHP.reset(); bright.reset(); bassF.reset(); midF.reset()
                trebleF.reset(); presence.reset(); interstage.reset()
            }
        }
        toneKey = (voice, bass, mid, treble)
        let sr = sampleRate
        if isSuper {
            // Leave room for the 4x10's low-mid dip. Emphasize the pick above it.
            inHP.highpass(62, sampleRate: sr)
            bassF.lowShelf(140, gainDB: Double(bass - 0.5) * 20, sampleRate: sr)
            midF.peaking(1200, q: 0.95, gainDB: Double(mid - 0.83) * 16, sampleRate: sr)
            trebleF.highShelf(2000, gainDB: Double(treble - 0.5) * 20, sampleRate: sr)
            bright.peaking(2200, q: 2.3, gainDB: 3, sampleRate: sr)
            presence.peaking(3350, q: 2.1, gainDB: 5, sampleRate: sr)
        } else if isPlexi {
            inHP.highpass(95, sampleRate: sr)
            bright.highShelf(2500, gainDB: 5, sampleRate: sr)
            interstage.highpass(160, q: 0.6, sampleRate: sr)
            bassF.lowShelf(110, gainDB: Double(bass - 0.5) * 18, sampleRate: sr)
            midF.peaking(700, q: 0.7, gainDB: 3 + Double(mid - 0.5) * 14, sampleRate: sr)
            trebleF.highShelf(2200, gainDB: Double(treble - 0.5) * 18, sampleRate: sr)
            presence.peaking(3800, q: 0.9, gainDB: 2.5, sampleRate: sr)
        } else {
            inHP.highpass(70, sampleRate: sr)
            bassF.lowShelf(120, gainDB: Double(bass - 0.5) * 24, sampleRate: sr)
            midF.peaking(500, q: 0.8, gainDB: Double(mid - 1) * 12, sampleRate: sr)
            trebleF.highShelf(2800, gainDB: Double(treble - 0.5) * 24, sampleRate: sr)
        }
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        updateTone()
        if isSuper {
            processSuper(buffer, count: count)
        } else if isPlexi {
            processPlexi(buffer, count: count)
        } else {
            processBlackface(buffer, count: count)
        }
        if reverb > 0.001 {
            let tank = isSuper ? longSpring : spring
            tank.mix = reverb
            tank.process(buffer, count: count)
        }
        let out = master * 2
        for i in 0..<count {
            buffer[i] = tanhf(buffer[i] * 1.3) / 1.3 * out
        }
    }

    private func processSuper(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let drive = dbToGain(2 + gain * 24)
        let norm = 2.6 / max(2.6, drive)
        let bias: Float = 0.09
        let rest = tanhf(bias)
        for i in 0..<count {
            let x = trebleF.process(midF.process(bassF.process(inHP.process(buffer[i]))))
            let pre = tanhf(x * drive + bias) - rest
            // Let the first pick transient through before the supply sags on sustained notes.
            let load = pre * pre
            sag += (load - sag) * (load > sag ? sagAttack : sagRelease)
            let y = pre * norm / (1 + 0.38 * sag)
            buffer[i] = presence.process(bright.process(y))
        }
    }

    private func processBlackface(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let pre = dbToGain(4 + gain * 36)
        let bias: Float = 0.12
        let rest = tanhf(bias)
        let norm = 1 / max(1, pre * 0.35)
        for i in 0..<count {
            var x = inHP.process(buffer[i])
            x = trebleF.process(midF.process(bassF.process(x)))
            let v = x * pre + bias
            let s = v > 0 ? tanhf(v) : tanhf(v * 0.85) / 0.85
            buffer[i] = (s - rest) * norm
        }
    }

    private func processPlexi(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let pre1 = dbToGain(6 + gain * 22)
        let pre2 = dbToGain(2 + gain * 16)
        let bias: Float = 0.2
        let rest = tanhf(bias)
        let norm = 0.48 / max(1, pre2 * 0.6)
        for i in 0..<count {
            var x = bright.process(inHP.process(buffer[i]))
            x = tanhf(x * pre1)
            x = interstage.process(x)
            x = trebleF.process(midF.process(bassF.process(x)))
            let v = x * pre2 + bias
            let s = v > 0 ? tanhf(v) : tanhf(v * 0.7) / 0.7
            buffer[i] = presence.process((s - rest) * norm)
        }
    }
}
