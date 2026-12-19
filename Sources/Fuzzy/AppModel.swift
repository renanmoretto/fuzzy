import AVFoundation
import Combine
import CoreAudio
import FuzzyCore
import Foundation
import SwiftUI

final class Meters: ObservableObject {
    @Published var input: Float = -120
    @Published var output: Float = -120
    @Published var cpu: Double = 0
    @Published var problems = 0
    @Published var playhead = 0
    @Published var recordSeconds: Double = 0
    @Published var macAudioDetected = false
}

final class TunerModel: ObservableObject {
    @Published var reading: TunerReading?
    @Published var level: Float = -120
}

final class AppModel: ObservableObject {
    static let bufferSizes = [16, 32, 64, 128, 256, 512]

    let engine = AudioEngine()
    var chain: FXChain { engine.chain }
    let rig: Rig
    let store = PresetStore()
    let sessionStore = SessionStore()
    private var preferredInput: String?
    private var preferredOutput: String?
    private var autosave: AnyCancellable?
    @Published var recorder: Recorder?
    @Published var includeMacAudio = false
    @Published var macAudioDB: Float = -6 { didSet { loop?.backingGain = playbackGain } }
    @Published var reampOpen = false { didSet { if !reampOpen { stopLoop() } } }
    @Published private(set) var take: ReampTake?
    @Published private(set) var loadingTake = false
    @Published private(set) var exporting = false
    @Published private(set) var loop: ReampLoop?
    @Published var selection = 0..<0 { didSet { loop?.select(selection) } }
    @Published var dryPreview = false { didSet { loop?.dry = dryPreview } }
    @Published var playBacking = true { didSet { loop?.backingGain = playbackGain } }
    private var playbackGain: Float { playBacking ? dbToGain(macAudioDB) : 0 }

    @Published var recordingWarning: String?
    @Published var lastRecording: URL?
    let meters = Meters()
    let tunerModel = TunerModel()
    private let tuner = Tuner()
    private var lastTunerNote = ""

    @Published var presets: [Preset] = []
    @Published var current: Preset = Templates.srv
    private var baseline: Preset = Templates.srv
    @Published var tuning = false { didSet { tuningChanged(oldValue) } }

    @Published var devices: [AudioDevice] = []
    @Published var inputID: AudioDeviceID = 0 { didSet { deviceChosen("input", oldValue, inputID) } }
    @Published var outputID: AudioDeviceID = 0 { didSet { deviceChosen("output", oldValue, outputID) } }
    @Published var inputChannel = 0 { didSet { configChanged(oldValue != inputChannel) } }
    @Published var bufferFrames = 64 { didSet { configChanged(oldValue != bufferFrames) } }
    @Published var running = false
    @Published var status = "Stopped"

    private var suppressRestart = false
    private var timer: Timer?
    private var tunerTimer: Timer?
    private var ticks = 0

    var inputDevices: [AudioDevice] { devices.filter { $0.inputChannels > 0 } }
    var outputDevices: [AudioDevice] { devices.filter { $0.outputChannels > 0 } }
    var inputChannelCount: Int { devices.first { $0.id == inputID }?.inputChannels ?? 1 }
    var inputIsInterface: Bool { devices.first { $0.id == inputID }?.isInterface ?? false }

    init() {
        rig = Rig(chain: engine.chain)
        presets = store.all
        restoreSession()
        refreshDevices()
        pickBestDevices()
        AudioDevices.onDevicesChanged { [weak self] in self?.devicesChanged() }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        autosave = objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.saveSession() }
    }

    private func restoreSession() {
        guard let s = sessionStore.load() else {
            load(Templates.srv)
            return
        }
        load(presets.first { $0.id == s.template.id } ?? s.template)
        rig.load(s.board)
        chain.master.db = s.masterDB
        suppressRestart = true
        bufferFrames = AppModel.bufferSizes.contains(s.bufferFrames) ? s.bufferFrames : 64
        inputChannel = max(0, s.inputChannel)
        suppressRestart = false
        preferredInput = s.inputName
        preferredOutput = s.outputName
        Log.info("session restored template='\(current.name)' modified=\(isModified)")
    }

    func saveSession() {
        sessionStore.save(Session(template: current, board: rig.snapshot(name: current.name, id: current.id),
                                  masterDB: chain.master.db, bufferFrames: bufferFrames, inputChannel: inputChannel,
                                  inputName: preferredInput, outputName: preferredOutput))
    }

    func shutdown() {
        stopRecording()
        saveSession()
        stop()
    }

    func boot() {
        requestMic { [weak self] granted in
            guard let self else { return }
            if !granted {
                self.status = "Microphone access denied. Enable Fuzzy in System Settings > Privacy & Security > Microphone."
                return
            }
            if self.inputIsInterface {
                Log.info("interface detected, auto-starting")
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
        // Our private recording device must not trigger the hot-plug restart.
        devices = AudioDevices.all().filter { $0.id != recorder?.captureDevice }
        Log.info("devices: " + devices.map { "\($0.name)[\($0.id) in=\($0.inputChannels) out=\($0.outputChannels) \(Int($0.sampleRate))Hz]" }.joined(separator: ", "))
    }

    private func pickBestDevices() {
        suppressRestart = true
        defer { suppressRestart = false }
        inputID = DeviceDefaults.input(devices, preferred: preferredInput)?.id ?? AudioDevices.defaultInput()
        outputID = DeviceDefaults.output(devices, preferred: preferredOutput)?.id ?? AudioDevices.defaultOutput()
        if inputChannel >= inputChannelCount { inputChannel = 0 }
        Log.info("picked in=\(AudioDevices.name(inputID)) out=\(AudioDevices.name(outputID)) interface=\(inputIsInterface)")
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

    private func deviceChosen(_ role: String, _ old: AudioDeviceID, _ new: AudioDeviceID) {
        guard old != new else { return }
        if !suppressRestart {
            let name = AudioDevices.name(new)
            if role == "input" { preferredInput = name } else { preferredOutput = name }
            Log.info("ui \(role) device -> \(name) (remembered)")
        }
        if role == "input", !suppressRestart, inputChannel >= inputChannelCount {
            suppressRestart = true
            inputChannel = 0
            suppressRestart = false
        }
        configChanged(true)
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
        stopLoop()
        stopRecording()
        do {
            try engine.start(EngineConfig(input: inputID, output: outputID, inputChannel: inputChannel, bufferFrames: bufferFrames))
            running = true
            meters.problems = 0
            status = String(format: "%@ • %.0f Hz • buffer %d • ~%.1f ms round trip",
                            engine.duplex ? "Interface (duplex)" : "Split devices", engine.sampleRate, engine.bufferFrames, engine.latencyMs)
        } catch {
            running = false
            status = "Start failed: \(error)"
            Log.error(status)
        }
    }

    func stop() {
        stopLoop()
        stopRecording()
        engine.stop()
        running = false
        status = "Stopped"
    }

    private func tick() {
        guard running else {
            if meters.input > -120 { meters.input = -120; meters.output = -120 }
            return
        }
        if let loop { meters.playhead = loop.position }
        if let r = recorder {
            meters.recordSeconds = r.seconds
            meters.macAudioDetected = r.macAudioDetected
        }
        let s = engine.stats
        meters.input = AudioEngine.db(s.inputPeak)
        meters.output = AudioEngine.db(s.outputPeak)
        meters.cpu = engine.cpuLoad
        meters.problems = s.underruns + s.drops + s.overloads + s.renderErrors
        ticks += 1
        if ticks % 50 == 0 {
            Log.info("stats \(engine.takeStatsLine())")
        } else {
            s.inputPeak = 0
            s.outputPeak = 0
        }
    }

    func toggleRecording() {
        recorder == nil ? startRecording() : stopRecording()
    }

    func startRecording(dry: Bool = false) {
        guard running, recorder == nil, loop == nil, !loadingTake, !tuning else { return }
        let url = dry ? Recorder.wavURL(template: current.name, dry: true) : Recorder.defaultURL(template: current.name)
        do {
            let r = try Recorder(url: url, engine: engine, macAudioDB: includeMacAudio ? macAudioDB : nil, dry: dry)
            r.start()
            engine.startRecording(dry: dry)
            meters.recordSeconds = 0
            meters.macAudioDetected = false
            recorder = r
            Log.info("recording started \(url.lastPathComponent)")
        } catch {
            let message = "Couldn’t start recording. \(error)"
            recordingWarning = includeMacAudio ? message + "\n\n" + macAudioHelp : message
            Log.error(message)
        }
    }

    private let macAudioHelp = "Check Fuzzy’s access in System Settings → Privacy & Security → Screen & System Audio Recording. You can also turn off Include Mac Audio to record guitar alone."

    func stopRecording() {
        guard let r = recorder else { return }
        engine.stopTransport()
        let secs = r.stop()
        recorder = nil
        lastRecording = r.url
        if r.failed || r.framesWritten == 0 {
            recordingWarning = "Couldn’t save a complete take. Check available disk space and try again."
        } else if engine.recordDrops > 0 {
            recordingWarning = "The recording dropped \(engine.recordDrops) samples. Check the take for gaps."
        } else if includeMacAudio && !r.macAudioDetected {
            recordingWarning = "No Mac audio was detected in this take. Check that your backing track is playing.\n\n" + macAudioHelp
        }
        if r.dry && !r.failed && r.framesWritten > 0 {
            openTake(r.url)
        }
        Log.info(String(format: "recording saved %@ seconds=%.1f drops=%d", r.url.path, secs, engine.recordDrops))
    }

    func revealLastRecording() {
        guard let url = lastRecording else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        Log.info("reveal recording \(url.lastPathComponent)")
    }

    func renameCurrent(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !current.builtIn, !trimmed.isEmpty, trimmed != current.name else { return }
        let old = current.name
        var stored = store.user.first { $0.id == current.id } ?? current
        stored.name = trimmed
        store.save(stored)
        current.name = trimmed
        baseline.name = trimmed
        presets = store.all
        Log.info("template renamed '\(old)' -> '\(trimmed)'")
    }

    var isModified: Bool { rig.snapshot(name: current.name, id: current.id) != baseline }

    func load(_ preset: Preset) {
        rig.load(preset)
        current = preset
        baseline = rig.snapshot(name: preset.name, id: preset.id)
        Log.info("ui template selected '\(preset.name)'")
    }

    func reloadCurrent() { load(current) }

    func saveCurrent() {
        guard !current.builtIn else { return }
        current = store.save(rig.snapshot(name: current.name, id: current.id))
        baseline = rig.snapshot(name: current.name, id: current.id)
        presets = store.all
    }

    func saveAs(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        current = store.save(rig.snapshot(name: trimmed))
        baseline = rig.snapshot(name: current.name, id: current.id)
        presets = store.all
    }

    func deleteCurrent() {
        guard !current.builtIn else { return }
        store.delete(current.id)
        presets = store.all
        load(Templates.srv)
    }

    func add(_ kind: PedalKind) {
        rig.add(kind)
        objectWillChange.send()
    }

    func remove(_ id: UUID) {
        rig.remove(id)
        objectWillChange.send()
    }

    func move(_ id: UUID, by offset: Int) {
        rig.move(id, by: offset)
        objectWillChange.send()
    }

    func move(_ id: UUID, to index: Int) {
        rig.move(id, to: index)
        objectWillChange.send()
    }

    func setEnabled(_ pedal: Pedal, _ on: Bool) {
        pedal.enabled = on
        Log.info("pedal \(pedal.name) \(on ? "on" : "off")")
        objectWillChange.send()
    }

    func set(_ param: Param, _ value: Float) {
        param.value = value
        objectWillChange.send()
    }

    func committed(_ pedal: Pedal, _ param: Param) {
        Log.info("param \(pedal.name).\(param.key)=\(String(format: "%.3f", param.value)) (\(param.display))")
    }

    func reset(_ pedal: Pedal) {
        pedal.resetToDefaults()
        Log.info("pedal \(pedal.name) reset to defaults")
        objectWillChange.send()
    }

    var masterDB: Float {
        get { chain.master.db }
        set {
            chain.master.db = newValue
            objectWillChange.send()
        }
    }

    var bypass: Bool {
        get { chain.bypass }
        set {
            chain.bypass = newValue
            Log.info("bypass \(newValue ? "on" : "off")")
            objectWillChange.send()
        }
    }

    private func tuningChanged(_ old: Bool) {
        guard old != tuning else { return }
        if tuning { stopLoop() }
        engine.tuning = tuning
        Log.info("tuner \(tuning ? "on (output muted)" : "off")")
        tunerTimer?.invalidate()
        tunerTimer = nil
        guard tuning else { return }
        tuner.reset()
        tuner.sampleRate = engine.sampleRate > 0 ? engine.sampleRate : 48000
        tunerModel.reading = nil
        lastTunerNote = ""
        tunerTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.tunerTick() }
    }

    private func tunerTick() {
        tuner.push(from: engine.tunerTap)
        let r = tuner.update()
        tunerModel.reading = r
        tunerModel.level = tuner.levelDB
        let note = r.map { "\($0.note)\($0.octave)" } ?? ""
        if note != lastTunerNote {
            lastTunerNote = note
            if let r { Log.info(String(format: "tuner %@%d %.1f Hz %+.0f cents", r.note, r.octave, r.frequency, r.cents)) }
        }
    }
}

extension AppModel {
    func openTake(_ url: URL) {
        guard recorder == nil, !loadingTake else { return }
        stopLoop()
        loadingTake = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try ReampTake(url: url) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loadingTake = false
                switch result {
                case .success(let take):
                    self.take = take
                    self.selection = 0..<take.count
                    self.dryPreview = false
                    self.playBacking = take.hasBacking
                    self.meters.playhead = 0
                    Log.info(String(format: "reamp take opened %@ frames=%d rate=%.0f backing=%@", url.path, take.count, take.rate, take.hasBacking ? "yes" : "no"))
                case .failure(let error):
                    Log.error("reamp take open failed \(url.path): \(error.localizedDescription)")
                    self.recordingWarning = "Couldn’t open the take. \(error.localizedDescription)"
                }
            }
        }
    }

    func toggleLoop() {
        if loop != nil { stopLoop(); return }
        guard let take, !loadingTake, running, recorder == nil, !tuning else { return }
        do {
            let player = try ReampLoop(take: take, range: selection, outputRate: engine.sampleRate)
            player.dry = dryPreview
            player.backingGain = playbackGain
            meters.playhead = selection.lowerBound
            loop = player
            engine.play(player)
            Log.info("reamp loop start range=\(selection.lowerBound)..<\(selection.upperBound) dry=\(dryPreview)")
        } catch {
            Log.error("reamp loop failed: \(error.localizedDescription)")
            recordingWarning = error.localizedDescription
        }
    }

    func stopLoop() {
        guard loop != nil else { return }
        engine.stopTransport()
        loop = nil
        Log.info("reamp loop stop")
    }

    func exportLoop() {
        guard let take, !exporting, !loadingTake, recorder == nil, !bypass else { return }
        let board = rig.snapshot(name: current.name)
        let url = Recorder.wavURL(template: board.name, dry: false)
        let range = selection
        let level = masterDB
        let backing = playbackGain
        exporting = true
        Log.info("reamp export start \(url.path) range=\(range.lowerBound)..<\(range.upperBound)")
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                try take.export(to: url, range: range, preset: board, masterDB: level, backingGain: backing)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.exporting = false
                switch result {
                case .success:
                    Log.info("reamp export saved \(url.path)")
                    self.lastRecording = url
                    self.revealLastRecording()
                case .failure(let error):
                    Log.error("reamp export failed \(url.path): \(error.localizedDescription)")
                    self.recordingWarning = "Couldn’t export the loop. \(error.localizedDescription)"
                }
            }
        }
    }
}
