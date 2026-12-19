import CoreAudio
import Foundation

/// A private, input-only aggregate. The tap never routes audio to the guitar monitor.
final class MacAudioCapture {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private(set) var device = AudioDeviceID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?

    func start(engine: AudioEngine, levelDB: Float) throws -> MacAudioMix {
        var pid = getpid()
        var process = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: process))
        var address = AudioDevices.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                             UInt32(MemoryLayout.size(ofValue: pid)), &pid, &size, &process),
                  "Find Fuzzy audio process")
        guard process != kAudioObjectUnknown else { throw EngineError.noChannels("Fuzzy process") }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [process])
        description.name = "Fuzzy Mac Audio"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "Create Mac audio tap")

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Fuzzy Recording",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]]
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &device), "Create recording device")
        let rate = AudioDevices.sampleRate(device)
        guard rate > 0, AudioDevices.channels(device, kAudioObjectPropertyScopeInput) == 2 else {
            throw EngineError.noChannels("stereo Mac audio")
        }
        let mix = MacAudioMix(rate: rate, levelDB: levelDB) { engine.guitarStartTime }
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { now, input, timestamp, _, _ in
            let clock = timestamp.pointee.mFlags.contains(.hostTimeValid) ? timestamp : now
            mix.append(input, at: Double(AudioConvertHostTimeToNanos(clock.pointee.mHostTime)) * 1e-9)
        }, "Configure Mac audio")
        try check(AudioDeviceStart(device, proc), "Start Mac audio")
        return mix
    }

    deinit {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
    }

    private func check(_ status: OSStatus, _ action: String) throws {
        if status != noErr { throw EngineError.osStatus(action, status) }
    }
}
