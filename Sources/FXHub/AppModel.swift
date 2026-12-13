import AVFoundation
import CoreAudio
import FXCore
import Foundation
import SwiftUI

final class AppModel: ObservableObject {
    static let bufferSizes = [16, 32, 64, 128, 256, 512]

    let engine = AudioEngine()
    var chain: FXChain { engine.chain }

    @Published var devices: [AudioDevice] = []
    @Published var inputID: AudioDeviceID = 0 { didSet { configChanged(oldValue != inputID) } }
    @Published var outputID: AudioDeviceID = 0 { didSet { configChanged(oldValue != outputID) } }
    @Published var inputChannel = 0 { didSet { configChanged(oldValue != inputChannel) } }
    @Published var bufferFrames = 64 { didSet { configChanged(oldValue != bufferFrames) } }
    @Published var running = false
    @Published var status = "Stopped"
    @Published var inputLevel: Float = -120
    @Published var outputLevel: Float = -120
    @Published var cpu: Double = 0
    @Published var problems = 0

    private var suppressRestart = false
    private var timer: Timer?
    private var ticks = 0

    var inputDevices: [AudioDevice] { devices.filter { $0.inputChannels > 0 } }
    var outputDevices: [AudioDevice] { devices.filter { $0.outputChannels > 0 } }
    var inputChannelCount: Int { devices.first { $0.id == inputID }?.inputChannels ?? 1 }

    init() {
        refreshDevices()
        pickBestDevices()
        AudioDevices.onDevicesChanged { [weak self] in self?.devicesChanged() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func boot() {
        requestMic { [weak self] granted in
            guard let self else { return }
            if !granted {
                self.status = "Microphone access denied. Enable FXHub in System Settings > Privacy & Security > Microphone."
                return
            }
            if self.inputID == self.outputID, self.inputID != 0 {
                Log.info("interface detected at launch, auto-starting")
                self.start()
            } else {
                self.status = "No audio interface found. Plug it in, or pick devices and press Start (watch out for speaker feedback)."
            }
        }
    }

    private func requestMic(_ done: @escaping (Bool) -> Void) {
        let state = AVCaptureDevice.authorizationStatus(for: .audio)
        Log.info("microphone permission status=\(state.rawValue)")
        switch state {
        case .authorized: done(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                Log.info("microphone permission granted=\(ok)")
                DispatchQueue.main.async { done(ok) }
            }
        default: done(false)
        }
    }

    func refreshDevices() {
        devices = AudioDevices.all()
        Log.info("devices: " + devices.map { "\($0.name)[\($0.id) in=\($0.inputChannels) out=\($0.outputChannels) \(Int($0.sampleRate))Hz]" }.joined(separator: ", "))
    }

    private func pickBestDevices() {
        suppressRestart = true
        defer { suppressRestart = false }
        if let iface = devices.first(where: { $0.inputChannels > 0 && $0.outputChannels > 0 }) {
            inputID = iface.id
            outputID = iface.id
        } else {
            inputID = AudioDevices.defaultInput()
            outputID = AudioDevices.defaultOutput()
        }
        inputChannel = 0
        Log.info("picked in=\(AudioDevices.name(inputID)) out=\(AudioDevices.name(outputID))")
    }

    private func devicesChanged() {
        let before = Set(devices.map(\.id))
        refreshDevices()
        let after = Set(devices.map(\.id))
        let lost = !after.contains(inputID) || !after.contains(outputID)
        let added = !after.subtracting(before).isEmpty
        Log.info("device list changed added=\(added) lostCurrent=\(lost)")
        if lost || added {
            stop()
            pickBestDevices()
            boot()
        }
    }

    private func configChanged(_ changed: Bool) {
        guard changed, !suppressRestart else { return }
        if inputChannel >= inputChannelCount {
            inputChannel = 0
            return
        }
        if running { start() }
    }

    func start() {
        do {
            try engine.start(EngineConfig(input: inputID, output: outputID, inputChannel: inputChannel, bufferFrames: bufferFrames))
            running = true
            problems = 0
            status = String(format: "%@ • %.0f Hz • buffer %d • ~%.1f ms round trip",
                            engine.duplex ? "Interface (duplex)" : "Split devices", engine.sampleRate, engine.bufferFrames, engine.latencyMs)
        } catch {
            running = false
            status = "Start failed: \(error)"
            Log.error(status)
        }
    }

    func stop() {
        engine.stop()
        running = false
        status = "Stopped"
    }

    private func tick() {
        guard running else {
            inputLevel = -120
            outputLevel = -120
            return
        }
        let s = engine.stats
        inputLevel = AudioEngine.db(s.inputPeak)
        outputLevel = AudioEngine.db(s.outputPeak)
        cpu = engine.cpuLoad
        problems = s.underruns + s.drops + s.overloads + s.renderErrors
        ticks += 1
        if ticks % 50 == 0 {
            Log.info("stats \(engine.takeStatsLine())")
        } else {
            s.inputPeak = 0
            s.outputPeak = 0
        }
    }

    func binding(_ get: @escaping () -> Float, _ set: @escaping (Float) -> Void) -> Binding<Float> {
        Binding(get: get, set: { [weak self] v in
            set(v)
            self?.objectWillChange.send()
        })
    }

    func toggle(_ get: @escaping () -> Bool, _ set: @escaping (Bool) -> Void, _ label: String) -> Binding<Bool> {
        Binding(get: get, set: { [weak self] v in
            set(v)
            Log.info("\(label) \(v ? "on" : "off")")
            self?.objectWillChange.send()
        })
    }
}
