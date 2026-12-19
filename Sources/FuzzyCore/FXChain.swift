import Foundation
import Synchronization

final class Board {
    let pedals: ContiguousArray<Pedal>
    init(_ pedals: [Pedal]) { self.pedals = ContiguousArray(pedals) }
}

public final class FXChain {
    public var bypass = false
    public let master = Volume()
    public private(set) var sampleRate: Double = 48000
    public private(set) var pedals: [Pedal] = []

    private let current = Atomic<Int>(0)
    private var preparedAt: [ObjectIdentifier: Double] = [:]

    public init() {
        master.prepare(sampleRate: sampleRate)
        install(Board([]))
    }

    deinit {
        let raw = current.load(ordering: .acquiring)
        if raw != 0 { Unmanaged<Board>.fromOpaque(UnsafeRawPointer(bitPattern: raw)!).release() }
    }

    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        master.prepare(sampleRate: sampleRate)
        preparedAt = [:]
        for p in pedals {
            p.prepare(sampleRate: sampleRate)
            preparedAt[ObjectIdentifier(p)] = sampleRate
        }
        Log.info("chain prepared rate=\(sampleRate) pedals=\(pedals.count)")
    }

    public func setPedals(_ list: [Pedal]) {
        var fresh = 0
        var next: [ObjectIdentifier: Double] = [:]
        for p in list {
            let id = ObjectIdentifier(p)
            if preparedAt[id] != sampleRate {
                p.prepare(sampleRate: sampleRate)
                fresh += 1
            }
            next[id] = sampleRate
        }
        preparedAt = next
        pedals = list
        install(Board(list))
        Log.info("chain set [\(list.map(\.name).joined(separator: " > "))] newlyPrepared=\(fresh)")
    }

    private func install(_ board: Board) {
        let raw = Int(bitPattern: Unmanaged.passRetained(board).toOpaque())
        let old = current.exchange(raw, ordering: .acquiringAndReleasing)
        guard old != 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Unmanaged<Board>.fromOpaque(UnsafeRawPointer(bitPattern: old)!).release()
        }
    }

    public func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        if bypass { return }
        processPedals(buffer, count: count)
        processMaster(buffer, count: count)
    }

    func processPedals(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let raw = current.load(ordering: .acquiring)
        if raw != 0 {
            let board = Unmanaged<Board>.fromOpaque(UnsafeRawPointer(bitPattern: raw)!).takeUnretainedValue()
            for p in board.pedals where p.enabled {
                p.process(buffer, count: count)
            }
        }
    }

    func processMaster(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        master.process(buffer, count: count)
        for i in 0..<count {
            let x = buffer[i]
            buffer[i] = x.isFinite ? min(max(x, -1), 1) : 0
        }
    }
}
