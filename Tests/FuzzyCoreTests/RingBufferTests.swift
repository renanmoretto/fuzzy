import Testing
@testable import FuzzyCore

@Test func ringRoundsCapacityToPowerOfTwo() {
    #expect(RingBuffer(capacity: 1000).capacity == 1024)
}

@Test func ringWriteThenReadPreservesOrderAcrossWrap() {
    let rb = RingBuffer(capacity: 8)
    var out = [Float](repeating: 0, count: 8)
    for round in 0..<5 {
        let src: [Float] = (0..<6).map { Float(round * 10 + $0) }
        #expect(rb.write(src, count: 6) == 6)
        #expect(rb.available == 6)
        #expect(out.withUnsafeMutableBufferPointer { rb.read($0.baseAddress!, count: 6) } == 6)
        #expect(Array(out[0..<6]) == src)
    }
}

@Test func ringRejectsOverflowAndShortReads() {
    let rb = RingBuffer(capacity: 4)
    let src: [Float] = [1, 2, 3, 4, 5, 6]
    #expect(rb.write(src, count: 6) == 4)
    var out = [Float](repeating: 0, count: 6)
    #expect(out.withUnsafeMutableBufferPointer { rb.read($0.baseAddress!, count: 6) } == 4)
    #expect(Array(out[0..<4]) == [1, 2, 3, 4])
}

@Test func ringSkipAndReset() {
    let rb = RingBuffer(capacity: 8)
    let src: [Float] = [1, 2, 3, 4, 5]
    rb.write(src, count: 5)
    rb.skip(3)
    var out = [Float](repeating: 0, count: 2)
    out.withUnsafeMutableBufferPointer { _ = rb.read($0.baseAddress!, count: 2) }
    #expect(out == [4, 5])
    rb.write(src, count: 5)
    rb.reset()
    #expect(rb.available == 0)
}

@Test func ringConcurrentProducerConsumer() async {
    let rb = RingBuffer(capacity: 256)
    let total = 200_000
    let producer = Task.detached {
        var next: Float = 0
        var chunk = [Float](repeating: 0, count: 32)
        var sent = 0
        while sent < total {
            for i in 0..<32 { chunk[i] = next + Float(i) }
            let n = chunk.withUnsafeBufferPointer { rb.write($0.baseAddress!, count: min(32, total - sent)) }
            next += Float(n)
            sent += n
        }
    }
    var expected: Float = 0
    var ok = true
    var got = 0
    var buf = [Float](repeating: 0, count: 64)
    while got < total {
        let n = buf.withUnsafeMutableBufferPointer { rb.read($0.baseAddress!, count: 64) }
        for i in 0..<n where buf[i] != expected + Float(i) { ok = false }
        expected += Float(n)
        got += n
        if n == 0 { await Task.yield() }
    }
    await producer.value
    #expect(ok)
}
