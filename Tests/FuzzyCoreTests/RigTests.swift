import Testing
import Synchronization
@testable import FuzzyCore

@Test func chainRunsPedalsInOrder() {
    let c = FXChain()
    c.prepare(sampleRate: sr)
    let a = Volume(); a.db = -6
    let b = Volume(); b.db = -6
    a.prepare(sampleRate: sr)
    b.prepare(sampleRate: sr)
    c.setPedals([a, b])
    var x = [Float](repeating: 0.5, count: 4800)
    x.withUnsafeMutableBufferPointer { c.process($0.baseAddress!, count: $0.count) }
    #expect(abs(x.last! - 0.5 * dbToGain(-12)) < 1e-3)
    b.enabled = false
    var y = [Float](repeating: 0.5, count: 4800)
    y.withUnsafeMutableBufferPointer { c.process($0.baseAddress!, count: $0.count) }
    #expect(abs(y.last! - 0.5 * dbToGain(-6)) < 1e-3)
}

@Test func chainSwapWhileProcessingIsSafe() async {
    let c = FXChain()
    c.prepare(sampleRate: sr)
    let iterations = Atomic(0)
    let worker = Task.detached {
        var buf = [Float](repeating: 0.1, count: 64)
        for _ in 0..<20000 {
            buf.withUnsafeMutableBufferPointer { c.process($0.baseAddress!, count: 64) }
            iterations.add(1, ordering: .relaxed)
        }
        return buf.allSatisfy { $0.isFinite }
    }
    while iterations.load(ordering: .relaxed) == 0 { await Task.yield() }
    var swaps = 0
    while iterations.load(ordering: .relaxed) < 20000 {
        c.setPedals(swaps % 2 == 0 ? [Screamer(), Vibe()] : [Fuzz()])
        swaps += 1
    }
    #expect(await worker.value)
    #expect(swaps > 10)
}

@Test func rigLoadAddMoveRemoveSnapshot() {
    let rig = Rig(chain: FXChain())
    rig.load(Templates.srv)
    #expect(rig.slots.map(\.kind) == [.wah, .fuzz, .screamer, .vibe])
    #expect(rig.chain.pedals.count == 6)
    #expect(rig.chain.pedals.last === rig.cabinet)
    #expect(rig.slots[2].pedal.enabled)
    #expect(!rig.slots[0].pedal.enabled)
    #expect((rig.slots[2].pedal as? Screamer)?.drive == 0.2)

    let delay = rig.add(.delay)
    #expect(rig.slots.last?.id == delay.id)
    rig.move(delay.id, to: 0)
    #expect(rig.slots.first?.kind == .delay)
    rig.move(delay.id, by: 1)
    #expect(rig.slots[1].kind == .delay)
    rig.remove(rig.slots[0].id)
    #expect(rig.slots.map(\.kind) == [.delay, .fuzz, .screamer, .vibe])
    #expect(rig.chain.pedals.count == 6)

    rig.amp.gain = 0.9
    let snap = rig.snapshot(name: "Mine")
    let other = Rig(chain: FXChain())
    other.load(snap)
    #expect(other.slots.map(\.kind) == rig.slots.map(\.kind))
    #expect(other.amp.gain == 0.9)
    #expect(other.snapshot(name: "Mine", id: snap.id) == snap)
}

@Test func presetStoreSavesLoadsDeletes() throws {
    let url = tempFileURL()
    defer { removeFile(url) }
    let store = PresetStore(url: url)
    #expect(store.user.isEmpty)
    #expect(store.all.first?.builtIn == true)

    let rig = Rig(chain: FXChain())
    rig.load(Templates.srv)
    var p = store.save(rig.snapshot(name: "My SRV"))
    #expect(!p.builtIn)
    p.name = "My SRV 2"
    store.save(p)
    let reread = PresetStore(url: url)
    #expect(reread.user.count == 1)
    #expect(reread.user[0] == p)
    reread.delete(p.id)
    #expect(PresetStore(url: url).user.isEmpty)
}

@Test func sessionStoreRoundTripsAndRestoresEdits() throws {
    let url = tempFileURL()
    defer { removeFile(url) }
    let rig = Rig(chain: FXChain())
    rig.load(Templates.srv)
    let baseline = rig.snapshot(name: Templates.srv.name, id: Templates.srv.id)
    rig.slots[2].pedal.param("drive")!.value = 0.9
    rig.add(.delay)
    let board = rig.snapshot(name: Templates.srv.name, id: Templates.srv.id)
    #expect(board != baseline)

    SessionStore(url: url).save(Session(template: Templates.srv, board: board, masterDB: -6, bufferFrames: 32, inputChannel: 1, outputName: "EarPods"))
    let s = try #require(SessionStore(url: url).load())
    #expect(s.template == Templates.srv)
    #expect(s.masterDB == -6 && s.bufferFrames == 32 && s.inputChannel == 1)
    #expect(s.inputName == nil && s.outputName == "EarPods")

    let restored = Rig(chain: FXChain())
    restored.load(s.board)
    #expect(restored.snapshot(name: s.template.name, id: s.template.id) == board)
    #expect(restored.slots.last?.kind == .delay)
    #expect(abs(restored.slots[2].pedal.param("drive")!.value - 0.9) < 1e-6)
}

@Test func templateSwitchResetsAmpAndCabinetTails() {
    let chain = FXChain()
    let rig = Rig(chain: chain)
    rig.load(Templates.littleWing)
    var samples = sine(freq: 220, amp: 0.2, count: 4096)
    chain.process(&samples, count: samples.count)
    #expect(peakOf(samples) > 0.01)
    rig.load(Templates.srv)
    var quiet = [Float](repeating: 0, count: 4096)
    chain.process(&quiet, count: quiet.count)
    #expect(peakOf(quiet) < 0.00001)
}
