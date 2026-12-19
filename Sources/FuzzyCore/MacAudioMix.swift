import CoreAudio
import Synchronization

/// Single producer (Core Audio tap) and single consumer (recorder queue).
/// Host timestamps keep gaps silent and allow the Mac and guitar to use different clocks.
final class MacAudioMix {
    private struct Frame {
        var time: Double
        var left: Float
        var right: Float
    }

    private let capacity = 1 << 18
    private let frames: UnsafeMutablePointer<Frame>
    private let writePos = Atomic<Int>(0)
    private let readPos = Atomic<Int>(0)
    private let step: Double
    private let gain: Float
    private let guitarStart: () -> Double
    private let detected = Atomic<Bool>(false)
    var hasSignal: Bool { detected.load(ordering: .relaxed) }

    init(rate: Double, levelDB: Float, guitarStart: @escaping () -> Double) {
        step = 1 / rate
        gain = dbToGain(levelDB)
        self.guitarStart = guitarStart
        frames = .allocate(capacity: capacity)
        frames.initialize(repeating: Frame(time: 0, left: 0, right: 0), count: capacity)
    }

    deinit { frames.deallocate() }

    func append(_ buffers: UnsafePointer<AudioBufferList>, at time: Double) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: buffers))
        guard let first = list.first, let left = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let stride = Int(first.mNumberChannels)
        let right: UnsafePointer<Float>
        if stride == 2 {
            right = UnsafePointer(left + 1)
        } else if stride == 1, list.count == 2, list[1].mDataByteSize == first.mDataByteSize,
                  let data = list[1].mData {
            right = UnsafePointer(data.assumingMemoryBound(to: Float.self))
        } else { return }

        let start = writePos.load(ordering: .relaxed)
        let free = capacity - (start - readPos.load(ordering: .acquiring))
        let count = min(free, Int(first.mDataByteSize) / (4 * stride))
        for i in 0..<count {
            frames[(start + i) & (capacity - 1)] = Frame(time: time + Double(i) * step,
                                                        left: left[i * stride], right: right[i * stride])
        }
        writePos.store(start + count, ordering: .releasing)
    }

    // The left plane contains the mono guitar on entry. Center it in the stereo mix.
    func mix(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
             offset: Int, count: Int, rate: Double, backingOnly: Bool = false) {
        let start = guitarStart() + Double(offset) / rate
        let end = writePos.load(ordering: .acquiring)
        var pos = readPos.load(ordering: .relaxed)
        var peak: Float = 0
        for i in 0..<count {
            let time = start + Double(i) / rate
            while pos + 1 < end && frames[(pos + 1) & (capacity - 1)].time <= time { pos += 1 }
            var l: Float = 0, r: Float = 0
            if pos < end {
                let a = frames[pos & (capacity - 1)]
                let delta = time - a.time
                if delta >= 0 && delta < step * 1.5 {
                    l = a.left
                    r = a.right
                    if pos + 1 < end {
                        let b = frames[(pos + 1) & (capacity - 1)]
                        let span = b.time - a.time
                        if span > 0 && span < step * 1.5 {
                            let t = Float(delta / span)
                            l += t * (b.left - l)
                            r += t * (b.right - r)
                        }
                    }
                }
            }
            peak = max(peak, abs(l), abs(r))
            if backingOnly {
                left[i] = l
                right[i] = r
            } else {
                let guitar = left[i]
                left[i] = max(-1, min(1, (guitar + gain * l) * 0.65))
                right[i] = max(-1, min(1, (guitar + gain * r) * 0.65))
            }
        }
        if peak > 0.0001 { detected.store(true, ordering: .relaxed) }
        readPos.store(pos, ordering: .releasing)
    }
}
