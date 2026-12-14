import Foundation

public final class Feedback: Pedal {
    public let name = "Feedback"
    public var enabled = true
    public var mode: Float = 1
    public var waitMs: Float = 800
    public var riseMs: Float = 2000
    public var level: Float = 0.6

    public private(set) var bloom: Float = 0
    public private(set) var noteFrequency: Double = 0

    private static let capacity = 4096
    private static let windowLength = 1024
    private static let hop = 512
    private static let minFreq = 70.0
    private static let maxFreq = 1400.0
    private static let gateDB: Float = -55
    private static let muteRatio: Float = 0.05
    private static let changeCents = 60.0

    private var sampleRate: Double = 48000
    private let ring = UnsafeMutablePointer<Float>.allocate(capacity: Feedback.capacity)
    private let window = UnsafeMutablePointer<Float>.allocate(capacity: Feedback.capacity)
    private let d: UnsafeMutablePointer<Float>
    private let cmnd: UnsafeMutablePointer<Float>
    private let diff = UnsafeMutablePointer<Float>.allocate(capacity: Feedback.capacity)
    private var decimate = 2
    private var history = 2048
    private let tauCapacity: Int

    private var writePos = 0
    private var sinceHop = 0
    private var env: Float = 0
    private var envRelease: Float = 0
    private var notePeak: Float = 0
    private var held: Double = 0
    private var quiet: Double = 0
    private var target: Double = 0
    private var freq: Double = 0
    private var glide: Double = 0
    private var phase: Double = 0
    private var drift: Double = 0
    private var releaseCoef: Float = 0

    public init() {
        tauCapacity = Int(36000 / Feedback.minFreq) + 4
        d = .allocate(capacity: tauCapacity)
        cmnd = .allocate(capacity: tauCapacity)
        ring.initialize(repeating: 0, count: Feedback.capacity)
        window.initialize(repeating: 0, count: Feedback.capacity)
        diff.initialize(repeating: 0, count: Feedback.capacity)
        d.initialize(repeating: 0, count: tauCapacity)
        cmnd.initialize(repeating: 0, count: tauCapacity)
    }

    deinit {
        ring.deallocate()
        window.deallocate()
        d.deallocate()
        cmnd.deallocate()
        diff.deallocate()
    }

    public var params: [Param] {
        [Param(self, \.mode, "mode", "Pitch", 0...2, 1, .choice(["Note", "Octave", "Octave+5th"])),
         Param(self, \.waitMs, "wait", "Wait", 100...3000, 800, .ms),
         Param(self, \.riseMs, "rise", "Rise", 200...6000, 2000, .ms),
         Param(self, \.level, "level", "Level", 0...1, 0.6)]
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        decimate = min(4, max(1, Int((sampleRate / 24000).rounded())))
        history = Feedback.windowLength * decimate
        ring.update(repeating: 0, count: Feedback.capacity)
        writePos = 0
        sinceHop = 0
        env = 0
        envRelease = timeCoef(ms: 40, sampleRate: sampleRate)
        releaseCoef = timeCoef(ms: 80, sampleRate: sampleRate)
        glide = Double(onePoleCoef(cutoff: 8, sampleRate: sampleRate))
        notePeak = 0
        held = 0
        quiet = 0
        target = 0
        freq = 0
        phase = 0
        drift = 0
        bloom = 0
        noteFrequency = 0
    }

    private var harmonic: Double {
        switch Int(mode.rounded()) {
        case 0: return 1
        case 1: return 2
        default: return 3
        }
    }

    private func analyze() {
        let n = Feedback.windowLength
        let scale = 1 / Float(decimate)
        for i in 0..<n {
            var s: Float = 0
            for k in 0..<decimate { s += ring[(writePos + decimate * i + k) % history] }
            window[i] = s * scale
        }
        let hopSeconds = Double(Feedback.hop) / sampleRate
        let level = 20 * log10f(max(env, 1e-7))
        guard level > Feedback.gateDB, env > notePeak * Feedback.muteRatio else {
            quiet += hopSeconds
            if quiet > 0.05 {
                target = 0
                held = 0
                notePeak = 0
            }
            return
        }
        quiet = 0
        let found = PitchDetector.detect(window, count: n, sampleRate: sampleRate / Double(decimate),
                                         minFreq: Feedback.minFreq, maxFreq: Feedback.maxFreq, threshold: 0.15,
                                         d: d, cmnd: cmnd, diff: diff)
        guard let f = found else {
            if target > 0 { held += hopSeconds }
            return
        }
        if target == 0 || abs(1200 * log2(f / target)) > Feedback.changeCents {
            target = f
            held = 0
            notePeak = env
            return
        }
        target = target * 0.7 + f * 0.3
        held += hopSeconds
        notePeak = max(notePeak, env)
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let rise = Float(Double(Feedback.hop) / (Double(riseMs) * 0.001 * sampleRate))
        let wait = Double(waitMs) * 0.001
        let mult = harmonic
        let gain = level * 1.4
        let twoPi = 2 * Double.pi
        for i in 0..<count {
            let x = buffer[i]
            ring[writePos] = x
            writePos = (writePos + 1) % history
            let a = abs(x)
            env = a > env ? a : a + envRelease * (env - a)

            sinceHop += 1
            if sinceHop >= Feedback.hop {
                sinceHop = 0
                analyze()
                let blooming = target > 0 && held >= wait
                if blooming {
                    bloom = min(1, bloom + rise)
                    if freq == 0 { freq = target * mult }
                }
                noteFrequency = target
            }

            if !(target > 0 && held >= wait) {
                bloom *= releaseCoef
                if bloom < 1e-3 {
                    bloom = 0
                    freq = 0
                }
            }
            guard bloom > 0, freq > 0 else { continue }

            freq += glide * (target * mult - freq)
            drift += 0.7 / sampleRate
            if drift > 1 { drift -= 1 }
            let wobble = 1 + 0.0012 * sin(twoPi * drift)
            phase += freq * wobble / sampleRate
            if phase > 1 { phase -= 1 }
            let p = twoPi * phase
            let tone = Float(sin(p) + 0.22 * sin(2 * p) + 0.08 * sin(3 * p))
            let shaped = bloom * bloom
            buffer[i] = x + tanhf(tone * 1.3) * shaped * gain * notePeak
        }
    }
}
