import Accelerate
import Foundation

public struct TunerReading: Equatable {
    public let frequency: Double
    public let midi: Int
    public let cents: Double

    public static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public var note: String { TunerReading.names[((midi % 12) + 12) % 12] }
    public var octave: Int { midi / 12 - 1 }

    public init(frequency: Double, a4: Double = 440) {
        self.frequency = frequency
        let exact = 69 + 12 * log2(frequency / a4)
        midi = Int(exact.rounded())
        cents = (exact - Double(midi)) * 100
    }
}

public enum PitchDetector {
    public static func detect(_ x: UnsafePointer<Float>, count: Int, sampleRate: Double,
                              minFreq: Double = 60, maxFreq: Double = 1400, threshold: Float = 0.15) -> Double? {
        let tauMax = Int(sampleRate / minFreq)
        let d = UnsafeMutablePointer<Float>.allocate(capacity: tauMax + 2)
        let cmnd = UnsafeMutablePointer<Float>.allocate(capacity: tauMax + 2)
        let diff = UnsafeMutablePointer<Float>.allocate(capacity: max(count, 1))
        defer {
            d.deallocate()
            cmnd.deallocate()
            diff.deallocate()
        }
        return detect(x, count: count, sampleRate: sampleRate, minFreq: minFreq, maxFreq: maxFreq,
                      threshold: threshold, d: d, cmnd: cmnd, diff: diff)
    }

    public static func detect(_ x: UnsafePointer<Float>, count: Int, sampleRate: Double,
                              minFreq: Double, maxFreq: Double, threshold: Float,
                              d: UnsafeMutablePointer<Float>, cmnd: UnsafeMutablePointer<Float>,
                              diff: UnsafeMutablePointer<Float>) -> Double? {
        let tauMax = Int(sampleRate / minFreq)
        let tauMin = max(2, Int(sampleRate / maxFreq))
        let w = count - tauMax - 1
        guard w > tauMax / 2 else { return nil }

        for tau in 1...(tauMax + 1) {
            vDSP_vsub(x + tau, 1, x, 1, diff, 1, vDSP_Length(w))
            var s: Float = 0
            vDSP_svesq(diff, 1, &s, vDSP_Length(w))
            d[tau] = s
        }

        cmnd[0] = 1
        var running: Float = 0
        for tau in 1...(tauMax + 1) {
            running += d[tau]
            cmnd[tau] = running > 0 ? d[tau] * Float(tau) / running : 1
        }

        var best = -1
        var tau = tauMin
        while tau <= tauMax {
            if cmnd[tau] < threshold {
                while tau + 1 <= tauMax, cmnd[tau + 1] < cmnd[tau] { tau += 1 }
                best = tau
                break
            }
            tau += 1
        }
        guard best > 0 else { return nil }

        let y0 = cmnd[best - 1], y1 = cmnd[best], y2 = cmnd[best + 1]
        let denom = y0 - 2 * y1 + y2
        let shift = denom != 0 ? 0.5 * (y0 - y2) / denom : 0
        let refined = Double(best) + Double(max(-1, min(1, shift)))
        return sampleRate / refined
    }
}

public final class Tuner {
    public static let windowSize = 4096
    public var sampleRate: Double = 48000
    public var gateDB: Float = -55
    public private(set) var reading: TunerReading?
    public private(set) var levelDB: Float = -120

    private var window = [Float](repeating: 0, count: Tuner.windowSize)
    private var scratch = [Float](repeating: 0, count: Tuner.windowSize)
    private var smoothed: Double = 0
    private var misses = 0

    public init() {}

    public func reset() {
        window = [Float](repeating: 0, count: Tuner.windowSize)
        reading = nil
        smoothed = 0
        misses = 0
    }

    public func push(from ring: RingBuffer) {
        while true {
            let n = scratch.withUnsafeMutableBufferPointer { ring.read($0.baseAddress!, count: $0.count) }
            if n == 0 { break }
            push(Array(scratch[0..<n]))
        }
    }

    public func push(_ samples: [Float]) {
        if samples.count >= window.count {
            window = Array(samples.suffix(window.count))
        } else {
            window.removeFirst(samples.count)
            window.append(contentsOf: samples)
        }
    }

    @discardableResult
    public func update() -> TunerReading? {
        var rms: Float = 0
        vDSP_rmsqv(window, 1, &rms, vDSP_Length(window.count))
        levelDB = rms > 0 ? 20 * log10f(rms) : -120
        let freq: Double? = levelDB < gateDB ? nil : window.withUnsafeBufferPointer {
            PitchDetector.detect($0.baseAddress!, count: $0.count, sampleRate: sampleRate)
        }
        guard let f = freq else {
            misses += 1
            if misses > 4 {
                reading = nil
                smoothed = 0
            }
            return reading
        }
        misses = 0
        if smoothed == 0 || abs(1200 * log2(f / smoothed)) > 40 {
            smoothed = f
        } else {
            smoothed = smoothed * 0.6 + f * 0.4
        }
        reading = TunerReading(frequency: smoothed)
        return reading
    }
}
