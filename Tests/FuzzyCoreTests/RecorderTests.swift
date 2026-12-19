import AVFoundation
import Testing
import Darwin
@testable import FuzzyCore

@Test(arguments: [44100.0, 48000.0])
func recorderWritesPlayableM4A(rate sr: Double) throws {
    let url = tempM4A()
    defer { removeFile(url) }
    let ring = RingBuffer(capacity: 1 << 17)
    let rec = try Recorder(url: url, sampleRate: sr, source: ring)
    rec.start()
    var phase: Float = 0
    var block = [Float](repeating: 0, count: Int(sr) / 100)
    for _ in 0..<200 {
        for i in 0..<block.count {
            block[i] = 0.5 * sinf(phase)
            phase += 2 * .pi * 440 / Float(sr)
        }
        block.withUnsafeBufferPointer { _ = ring.write($0.baseAddress!, count: $0.count) }
    }
    let secs = rec.stop()
    #expect(abs(secs - 2.0) < 0.01)

    let (rate, samples) = try readAudioFile(url)
    #expect(rate == sr)
    #expect(abs(Double(samples.count) / rate - 2.0) < 0.1)
    let mid = Array(samples[Int(sr / 2)..<Int(sr * 1.5)])
    #expect(abs(rms(mid) - 0.3536) < 0.05)
    #expect(magnitude(mid[...], freq: 440 * 48000 / sr) > magnitude(mid[...], freq: 880 * 48000 / sr) * 10)
}

@Test func recorderFileNameIsSafe() {
    let url = recorderURL("SRV / Blues: v2")
    #expect(url.pathExtension == "m4a")
    #expect(!url.lastPathComponent.contains("/"))
    #expect(!url.lastPathComponent.contains(":"))
    #expect(url.path.contains("Music/Fuzzy"))
}

@Test func recorderMixesStereoMacAudioAtADifferentRate() throws {
    let url = tempM4A()
    defer { removeFile(url) }
    let ring = RingBuffer(capacity: 1 << 17)
    let mix = MacAudioMix(rate: 44100, levelDB: -6) { 100 }
    let rec = try Recorder(url: url, sampleRate: sr, source: ring, mix: mix)
    rec.start()

    // Mac audio begins 250 ms into the take. Use different tones in each channel.
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
    let backing = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100))
    backing.frameLength = backing.frameCapacity
    let planes = try #require(backing.floatChannelData)
    for i in 0..<44100 {
        let phase = 2 * Double.pi * Double(i) / 44100
        planes[0][i] = Float(0.4 * sin(phase * 660))
        planes[1][i] = Float(0.4 * sin(phase * 880))
    }
    mix.append(backing.audioBufferList, at: 100.25)
    let guitar = sine(freq: 440, amp: 0.4, count: 72000)
    guitar.withUnsafeBufferPointer { _ = ring.write($0.baseAddress!, count: $0.count) }
    #expect(rec.stop() == 1.5)
    #expect(rec.macAudioDetected)

    let file = try AVAudioFile(forReading: url)
    try #require(file.processingFormat.channelCount == 2)
    let buf = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 72000))
    try file.read(into: buf)
    try #require(buf.frameLength >= 69600)
    for channel in 0..<2 {
        let x = Array(UnsafeBufferPointer(start: buf.floatChannelData![channel], count: Int(buf.frameLength)))
        let track = channel == 0 ? 660.0 : 880.0
        let other = channel == 0 ? 880.0 : 660.0
        let middle = x[24000..<48000]
        #expect(abs(magnitude(middle, freq: 440) - 0.26) < 0.04)
        #expect(abs(magnitude(middle, freq: track) - 0.13) < 0.04)
        #expect(magnitude(middle, freq: other) < 0.01)
        #expect(magnitude(x[2400..<9600], freq: track) < 0.01)
        #expect(magnitude(x[64800..<69600], freq: track) < 0.01)
    }
}

@Test func macAudioMixHandlesInterleavedAudioAndGaps() {
    let mix = MacAudioMix(rate: sr, levelDB: 0) { 0 }
    let block: [Float] = [1, -1, 0, 0]
    block.withUnsafeBytes { bytes in
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
            mNumberChannels: 2, mDataByteSize: UInt32(bytes.count),
            mData: UnsafeMutableRawPointer(mutating: bytes.baseAddress)))
        mix.append(&list, at: 0)
        mix.append(&list, at: 6 / sr)
    }
    var left = [Float](repeating: 1, count: 8)
    var right = [Float](repeating: 0, count: 8)
    mix.mix(left: &left, right: &right, offset: 0, count: 8, rate: sr)
    #expect(left == [1, 0.65, 0.65, 0.65, 0.65, 0.65, 1, 0.65])
    #expect(right == [0, 0.65, 0.65, 0.65, 0.65, 0.65, 0, 0.65])
}
