import CoreAudio
import Foundation

public struct AudioDevice: Hashable, Identifiable {
    public let id: AudioDeviceID
    public let name: String
    public let inputChannels: Int
    public let outputChannels: Int
    public let sampleRate: Double
    public let transport: UInt32

    public init(id: AudioDeviceID, name: String, inputChannels: Int, outputChannels: Int, sampleRate: Double, transport: UInt32) {
        self.id = id
        self.name = name
        self.inputChannels = inputChannels
        self.outputChannels = outputChannels
        self.sampleRate = sampleRate
        self.transport = transport
    }

    public var isHeadset: Bool {
        let n = name.lowercased()
        return ["earpods", "airpods", "headset", "headphone"].contains { n.contains($0) }
    }

    public var isInterface: Bool {
        transport == kAudioDeviceTransportTypeUSB && inputChannels > 0 && !isHeadset
    }
}

public enum DeviceDefaults {
    public static func input(_ devices: [AudioDevice], preferred: String?) -> AudioDevice? {
        let ins = devices.filter { $0.inputChannels > 0 }
        let pref = ins.first { $0.name == preferred }
        if let pref, pref.isInterface { return pref }
        if let iface = input(devices), iface.isInterface { return iface }
        return pref ?? input(devices)
    }

    public static func output(_ devices: [AudioDevice], preferred: String?) -> AudioDevice? {
        devices.first { $0.outputChannels > 0 && $0.name == preferred } ?? output(devices)
    }

    public static func input(_ devices: [AudioDevice]) -> AudioDevice? {
        devices.filter(\.isInterface).max { $0.inputChannels < $1.inputChannels }
            ?? devices.first { $0.inputChannels > 0 && $0.transport == kAudioDeviceTransportTypeBuiltIn }
    }

    public static func output(_ devices: [AudioDevice]) -> AudioDevice? {
        devices.first { $0.outputChannels > 0 && $0.isHeadset && $0.transport != kAudioDeviceTransportTypeBluetooth }
            ?? devices.first { $0.outputChannels > 0 && $0.transport == kAudioDeviceTransportTypeBuiltIn }
    }
}

public enum AudioDevices {
    static func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T: BitwiseCopyable>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ initial: T) -> T {
        var addr = address(sel, scope)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value)
        return status == noErr ? value : initial
    }

    static func set<T: BitwiseCopyable>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ value: T) -> OSStatus {
        var addr = address(sel)
        var v = value
        return AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &v)
    }

    public static func all() -> [AudioDevice] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { id in
            AudioDevice(id: id, name: name(id), inputChannels: channels(id, kAudioObjectPropertyScopeInput),
                        outputChannels: channels(id, kAudioObjectPropertyScopeOutput), sampleRate: sampleRate(id),
                        transport: get(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)))
        }
    }

    public static func name(_ id: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name else { return "Device \(id)" }
        return n.takeRetainedValue() as String
    }

    public static func channels(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    public static func defaultInput() -> AudioDeviceID {
        get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0))
    }

    public static func defaultOutput() -> AudioDeviceID {
        get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0))
    }

    public static func sampleRate(_ id: AudioDeviceID) -> Double {
        get(id, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, Float64(0))
    }

    public static func setSampleRate(_ id: AudioDeviceID, _ rate: Double) -> Bool {
        if sampleRate(id) == rate { return true }
        let status = set(id, kAudioDevicePropertyNominalSampleRate, Float64(rate))
        Log.info("set sample rate \(name(id)) -> \(rate) status=\(status)")
        for _ in 0..<50 where sampleRate(id) != rate { usleep(20_000) }
        return sampleRate(id) == rate
    }

    public static func bufferFrameRange(_ id: AudioDeviceID) -> ClosedRange<Int> {
        let r = get(id, kAudioDevicePropertyBufferFrameSizeRange, kAudioObjectPropertyScopeGlobal, AudioValueRange(mMinimum: 0, mMaximum: 0))
        return Int(r.mMinimum)...max(Int(r.mMinimum), Int(r.mMaximum))
    }

    public static func bufferFrames(_ id: AudioDeviceID) -> Int {
        Int(get(id, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal, UInt32(0)))
    }

    public static func setBufferFrames(_ id: AudioDeviceID, _ frames: Int) -> Int {
        let range = bufferFrameRange(id)
        let clamped = min(max(frames, range.lowerBound), range.upperBound)
        let status = set(id, kAudioDevicePropertyBufferFrameSize, UInt32(clamped))
        let actual = bufferFrames(id)
        Log.info("set buffer \(name(id)) requested=\(frames) range=\(range) status=\(status) actual=\(actual)")
        return actual
    }

    public static func latencyFrames(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
        let device = Int(get(id, kAudioDevicePropertyLatency, scope, UInt32(0)))
        let safety = Int(get(id, kAudioDevicePropertySafetyOffset, scope, UInt32(0)))
        var addr = address(kAudioDevicePropertyStreams, scope)
        var size: UInt32 = 0
        var stream = 0
        if AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size >= UInt32(MemoryLayout<AudioStreamID>.size) {
            var ids = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
            if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &ids) == noErr, let first = ids.first {
                stream = Int(get(first, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal, UInt32(0)))
            }
        }
        return device + safety + stream
    }

    public static func onDevicesChanged(_ handler: @escaping () -> Void) {
        var addr = address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main) { _, _ in handler() }
    }
}
