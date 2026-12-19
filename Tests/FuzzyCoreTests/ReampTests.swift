import AVFoundation
import Testing
@testable import FuzzyCore

private func wav() -> URL { tempFileURL().deletingPathExtension().appendingPathExtension("wav") }

private func writeTake(_ url: URL, samples: [Float], mix: MacAudioMix? = nil) throws -> ReampTake {
    let source = RingBuffer(capacity: samples.count)
    let recorder = try Recorder(url: url, sampleRate: sr, source: source, mix: mix, dry: true)
    recorder.start()
    _ = samples.withUnsafeBufferPointer { source.write($0.baseAddress!, count: $0.count) }
    recorder.stop()
    return try ReampTake(url: url)
}

private func board(_ pedals: [PedalSetting]) -> Preset {
    Preset(name: "test", pedals: pedals, amp: PedalSetting(.amp, enabled: false),
           cabinet: PedalSetting(.cabinet, enabled: false))
}

@Test(arguments: [true, false])
func captureTapPreservesWetMonitor(dry: Bool) throws {
    let engine = AudioEngine()
    engine.chain.master.db = -6
    engine.chain.prepare(sampleRate: sr)
    let input = sine(freq: 440, amp: 0.37, count: 4096)
    var monitor = input
    var scratch = [Float](repeating: 0, count: input.count)
    engine.startRecording(dry: dry)
    let stereo = engine.process(&monitor, right: &scratch, count: input.count, host: 0)
    engine.stopTransport()
    #expect(!stereo)
    #expect(abs(rms(monitor) / rms(input) - dbToGain(-6)) < 0.001)
    #expect(engine.recordTap.read(&scratch, count: input.count) == input.count)
    #expect(scratch == (dry ? input : monitor))
    _ = engine.process(&monitor, right: &scratch, count: input.count, host: 0)
    #expect(engine.recordTap.available == 0)
}

@Test func loopWrapsAtTrimAndReactsToRigAndPreview() throws {
    let url = wav()
    defer { removeFile(url) }
    let recorded = [Float](repeating: -0.1, count: 1024) + [Float](repeating: 0.42, count: 1024)
    let take = try writeTake(url, samples: recorded)
    #expect(try readAudioFile(url).samples == recorded)
    #expect(take.count == recorded.count)
    let player = try ReampLoop(take: take, range: 1024..<2048, outputRate: sr)
    let engine = AudioEngine()
    let rig = Rig(chain: engine.chain)
    rig.load(board([PedalSetting(.volume, ["db": -6])]))
    engine.play(player)
    func render(_ n: Int) -> [Float] {
        var mono = [Float](repeating: 0.9, count: n)
        var right = mono
        _ = engine.process(&mono, right: &right, count: n, host: 0)
        return mono
    }
    let wet = render(2304)
    #expect(player.position == 1280)
    #expect(wet[0] == 0 && wet[1024] == 0)
    #expect(abs(wet[1200] - 0.42 * dbToGain(-6)) < 0.001)
    player.dry = true
    #expect(render(256)[255] == 0.42)
    player.dry = false
    rig.load(board([]))
    #expect(abs(render(128)[0] - 0.42) < 0.00001)
    player.select(0..<1024)
    #expect(render(256)[128] == -0.1)
    engine.stopTransport()
    #expect(render(128)[0] == 0.9)
    #expect(try readAudioFile(url).samples == recorded)
}

@Test func loopKeepsPitchAndDurationAcrossDeviceRates() throws {
    let url = wav()
    defer { removeFile(url) }
    let take = try writeTake(url, samples: sine(freq: 440, amp: 0.25, count: 4800))
    let loop = try ReampLoop(take: take, range: 0..<4800, outputRate: 44100)
    var samples = [Float](repeating: 0, count: 2940)
    var right = samples
    let chain = FXChain()
    _ = loop.render(&samples, right: &right, count: 2940, chain: chain)
    #expect(abs(loop.position - 3200) <= 1)
    #expect(abs(magnitude(samples[200...], freq: 440 * sr / 44100) - 0.25) < 0.005)
    #expect(throws: ReampError.self) { try ReampLoop(take: take, range: 0..<4801, outputRate: sr) }
}

@Test func dryTakeKeepsBackingSeparateThroughStereoPlaybackAndExport() throws {
    let url = wav(), export = wav()
    let sidecar = ReampTake.backingURL(for: url)
    defer { removeFile(url); removeFile(sidecar); removeFile(export) }
    let mix = MacAudioMix(rate: sr, levelDB: -6) { 0 }
    let fmt = try #require(AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2))
    let buf = try #require(AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 12000))
    buf.frameLength = buf.frameCapacity
    let planes = try #require(buf.floatChannelData)
    planes[0].update(repeating: 0.2, count: 12000)
    planes[1].update(repeating: -0.4, count: 12000)
    mix.append(buf.audioBufferList, at: 0)
    let samples = [Float](repeating: 0.3, count: 12000)
    let take = try writeTake(url, samples: samples, mix: mix)
    #expect(take.hasBacking)
    #expect(try readAudioFile(url).samples == samples)
    let player = try ReampLoop(take: take, range: 0..<12000, outputRate: sr)
    let engine = AudioEngine()
    let preset = board([PedalSetting(.volume, ["db": -12])])
    Rig(chain: engine.chain).load(preset)
    player.backingGain = 0.5
    engine.play(player)
    var l = [Float](repeating: 0, count: 512), r = l
    #expect(engine.process(&l, right: &r, count: 512, host: 0))
    #expect(abs(l[300] - (0.3 * dbToGain(-12) + 0.1) * 0.65) < 0.001)
    #expect(abs(r[300] - (0.3 * dbToGain(-12) - 0.2) * 0.65) < 0.001)
    try take.export(to: export, range: 0..<12000, preset: preset, masterDB: 0, backingGain: 0.5)
    let file = try AVAudioFile(forReading: export)
    #expect(file.length == 12000)
    try #require(file.processingFormat.channelCount == 2)
    try file.read(into: buf)
    #expect(planes[0][300] == l[300])
    #expect(planes[1][300] == r[300])
    player.backingGain = 0
    #expect(!engine.process(&l, right: &r, count: 512, host: 0))
    #expect(abs(l[300] - 0.3 * dbToGain(-12)) < 0.001)
    #expect(throws: ReampError.self) { try ReampTake(url: sidecar) }
}

@Test func bounceRendersSelectionAndEchoWithoutOverwritingOriginal() throws {
    let url = wav(), export = wav()
    defer { removeFile(url); removeFile(export) }
    var samples = [Float](repeating: 0, count: 10000)
    samples[200] = 1
    samples[5000] = 0.4
    let take = try writeTake(url, samples: samples)
    let preset = board([PedalSetting(.delay, ["time": 200, "mix": 0.5, "feedback": 0])])
    try take.export(to: export, range: 4000..<8000, preset: preset, masterDB: -6)
    let bounced = try readAudioFile(export).samples
    try #require(bounced.count > 10600)
    #expect(peakOf(bounced[..<1000]) == 0)
    #expect(abs(bounced[1000] - 0.4 * dbToGain(-6)) < 0.001)
    #expect(abs(bounced[10600] - 0.2 * dbToGain(-6)) < 0.001)
    #expect(throws: (any Error).self) {
        try take.export(to: url, range: 0..<10000, preset: board([]), masterDB: 0)
    }
    #expect(try readAudioFile(url).samples == samples)
}

@Test func longDryTakeIncludesFinalPartialBlock() throws {
    let url = wav()
    defer { removeFile(url) }
    var samples = [Float](repeating: 0, count: 480000)
    samples[479800] = 0.65
    let take = try writeTake(url, samples: samples)
    #expect(take.count == samples.count)
    #expect(take.peaks.last == 1)
}

@Test func dryPreviewAdvancesDelayAndKeepsWetTailInTime() throws {
    let url = wav()
    defer { removeFile(url) }
    var samples = [Float](repeating: 0, count: 6000)
    samples[500] = 0.6
    let take = try writeTake(url, samples: samples)
    let player = try ReampLoop(take: take, range: 0..<samples.count, outputRate: sr)
    let chain = FXChain()
    Rig(chain: chain).load(board([PedalSetting(.delay, ["time": 50, "mix": 0.5, "feedback": 0])]))
    var mono = [Float](repeating: 0, count: 2048)
    var right = mono
    player.dry = true
    _ = player.render(&mono, right: &right, count: 2048, chain: chain)
    #expect(mono[500] == 0.6)
    player.dry = false
    _ = player.render(&mono, right: &right, count: 2048, chain: chain)
    #expect(abs(mono[500 + 2400 - 2048] - 0.3) < 0.0001)
}
