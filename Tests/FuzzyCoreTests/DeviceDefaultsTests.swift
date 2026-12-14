import Testing
import CoreAudio
@testable import FuzzyCore

private func dev(_ id: UInt32, _ name: String, _ i: Int, _ o: Int, _ t: UInt32) -> AudioDevice {
    AudioDevice(id: id, name: name, inputChannels: i, outputChannels: o, sampleRate: 48000, transport: t)
}

private let usb = kAudioDeviceTransportTypeUSB
private let builtIn = kAudioDeviceTransportTypeBuiltIn
private let iphone = dev(88, "iPhone Microphone", 1, 0, kAudioDeviceTransportTypeContinuityCaptureWired)
private let earpods = dev(98, "EarPods", 0, 2, usb)
private let earpodsMic = dev(104, "EarPods Microphone", 1, 0, usb)
private let codecOut = dev(90, "USB Audio CODEC", 0, 2, usb)
private let codecIn = dev(96, "USB Audio CODEC", 2, 0, usb)
private let macMic = dev(83, "MacBook Air Microphone", 1, 0, builtIn)
private let speakers = dev(76, "MacBook Air Speakers", 0, 2, builtIn)

@Test func interfaceInWithEarPodsOut() {
    let all = [iphone, earpods, earpodsMic, codecOut, codecIn, macMic, speakers]
    #expect(DeviceDefaults.input(all)?.id == 96)
    #expect(DeviceDefaults.output(all)?.id == 98)
    #expect(codecIn.isInterface)
    #expect(!earpodsMic.isInterface)
}

@Test func interfaceInWithSpeakersWhenNoEarPods() {
    let all = [iphone, codecOut, codecIn, macMic, speakers]
    #expect(DeviceDefaults.input(all)?.id == 96)
    #expect(DeviceDefaults.output(all)?.id == 76)
}

@Test func noInterfaceFallsBackToBuiltIn() {
    let all = [iphone, earpods, earpodsMic, macMic, speakers]
    #expect(DeviceDefaults.input(all)?.id == 83)
    #expect(DeviceDefaults.output(all)?.id == 98)
    #expect(all.allSatisfy { !$0.isInterface })
}

@Test func preferredDevicesRespectedButInterfaceWinsInput() {
    let all = [iphone, earpods, earpodsMic, codecOut, codecIn, macMic, speakers]
    #expect(DeviceDefaults.output(all, preferred: "MacBook Air Speakers")?.id == 76)
    #expect(DeviceDefaults.output(all, preferred: "Gone Device")?.id == 98)
    #expect(DeviceDefaults.input(all, preferred: "MacBook Air Microphone")?.id == 96)
    #expect(DeviceDefaults.input([macMic, iphone, speakers], preferred: "iPhone Microphone")?.id == 88)
    #expect(DeviceDefaults.input([macMic, iphone, speakers], preferred: nil)?.id == 83)
}
