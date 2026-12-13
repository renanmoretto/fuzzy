import Foundation
import Synchronization

public final class RingBuffer {
    public let capacity: Int
    private let mask: Int
    private let data: UnsafeMutablePointer<Float>
    private let writePos = Atomic<Int>(0)
    private let readPos = Atomic<Int>(0)

    public init(capacity: Int) {
        var c = 1
        while c < capacity { c <<= 1 }
        self.capacity = c
        mask = c - 1
        data = .allocate(capacity: c)
        data.initialize(repeating: 0, count: c)
    }

    deinit { data.deallocate() }

    public var available: Int {
        writePos.load(ordering: .acquiring) - readPos.load(ordering: .acquiring)
    }

    @discardableResult
    public func write(_ src: UnsafePointer<Float>, count: Int) -> Int {
        let w = writePos.load(ordering: .relaxed)
        let r = readPos.load(ordering: .acquiring)
        let n = min(count, capacity - (w - r))
        for i in 0..<n { data[(w + i) & mask] = src[i] }
        writePos.store(w + n, ordering: .releasing)
        return n
    }

    @discardableResult
    public func read(_ dst: UnsafeMutablePointer<Float>, count: Int) -> Int {
        let r = readPos.load(ordering: .relaxed)
        let w = writePos.load(ordering: .acquiring)
        let n = min(count, w - r)
        for i in 0..<n { dst[i] = data[(r + i) & mask] }
        readPos.store(r + n, ordering: .releasing)
        return n
    }

    public func skip(_ count: Int) {
        let r = readPos.load(ordering: .relaxed)
        let w = writePos.load(ordering: .acquiring)
        readPos.store(r + min(count, w - r), ordering: .releasing)
    }

    public func reset() {
        readPos.store(writePos.load(ordering: .acquiring), ordering: .releasing)
    }
}
