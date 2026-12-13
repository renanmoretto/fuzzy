import Foundation
@testable import FXCore

let sr: Double = 48000

func sine(freq: Double, amp: Float, count: Int) -> [Float] {
    (0..<count).map { amp * Float(sin(2 * Double.pi * freq * Double($0) / sr)) }
}

func run(_ fx: Effect, _ input: [Float], block: Int = 64) -> [Float] {
    var data = input
    data.withUnsafeMutableBufferPointer { p in
        var i = 0
        while i < p.count {
            let n = min(block, p.count - i)
            fx.process(p.baseAddress! + i, count: n)
            i += n
        }
    }
    return data
}

func peakOf(_ x: ArraySlice<Float>) -> Float { x.map { abs($0) }.max() ?? 0 }
func peakOf(_ x: [Float]) -> Float { peakOf(x[...]) }
