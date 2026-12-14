import Testing
@testable import FuzzyCore

@Test func listsDevicesWithSaneValues() {
    let devices = AudioDevices.all()
    for d in devices {
        #expect(!d.name.isEmpty)
        #expect(d.inputChannels >= 0 && d.outputChannels >= 0)
    }
    if let out = devices.first(where: { $0.outputChannels > 0 }) {
        #expect(out.sampleRate > 0)
        #expect(AudioDevices.bufferFrameRange(out.id).lowerBound > 0)
    }
}
