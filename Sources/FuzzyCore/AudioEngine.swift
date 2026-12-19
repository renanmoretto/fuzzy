import AudioToolbox
import CoreAudio
import Darwin
import Foundation
import Synchronization

public enum EngineError: Error, CustomStringConvertible {
    case osStatus(String, OSStatus)
    case sampleRateMismatch(Double, Double)
    case noChannels(String)

    public var description: String {
        switch self {
        case .osStatus(let what, let s): return "\(what) failed (OSStatus \(s))"
        case .sampleRateMismatch(let a, let b): return "input rate \(a) != output rate \(b)"
        case .noChannels(let what): return "no \(what) channels"
        }
    }
}

public final class EngineStats {
    public var callbacks = 0
    public var inputPeak: Float = 0
    public var outputPeak: Float = 0
    public var underruns = 0
    public var drops = 0
    public var renderErrors = 0
    public var maxRenderNs: UInt64 = 0
    public var overloads = 0
    public var lastFrames = 0
}

public struct EngineConfig: CustomStringConvertible {
    public var input: AudioDeviceID
    public var output: AudioDeviceID
    public var inputChannel: Int
    public var bufferFrames: Int

    public init(input: AudioDeviceID, output: AudioDeviceID, inputChannel: Int = 0, bufferFrames: Int = 64) {
        self.input = input
        self.output = output
        self.inputChannel = inputChannel
        self.bufferFrames = bufferFrames
    }

    public var description: String {
        "in=\(AudioDevices.name(input))(\(input)) ch=\(inputChannel + 1) out=\(AudioDevices.name(output))(\(output)) buffer=\(bufferFrames)"
    }
}

public final class AudioEngine {
    public let chain: FXChain
    public let stats = EngineStats()
    public private(set) var running = false
    public private(set) var duplex = false
    public private(set) var sampleRate: Double = 0
    public private(set) var bufferFrames = 0
    public private(set) var latencyMs: Double = 0
    public let tunerTap = RingBuffer(capacity: 16384)
    public var tuning = false
    public let recordTap = RingBuffer(capacity: 1 << 17)
    private let recordingOrigin = Atomic<Double>(0)
    private var recordingFrame = 0
    private enum Route {
        case record(dry: Bool)
        case loop(ReampLoop)
    }
    private var route: Route?
    private let routed = Atomic<Bool>(false)
    private let renderingRoute = Atomic<Bool>(false)

    public func stopTransport() {
        routed.store(false, ordering: .sequentiallyConsistent)
        while renderingRoute.load(ordering: .sequentiallyConsistent) { usleep(50) }
        route = nil
    }

    public func startRecording(dry: Bool) {
        stopTransport()
        recordingFrame = 0
        recordDrops = 0
        route = .record(dry: dry)
        routed.store(true, ordering: .sequentiallyConsistent)
    }

    public func play(_ loop: ReampLoop) {
        stopTransport()
        route = .loop(loop)
        routed.store(true, ordering: .sequentiallyConsistent)
    }

    var guitarStartTime: Double { recordingOrigin.load(ordering: .acquiring) }
    public var recordDrops = 0

    static let maxFrames = 4096

    private var outUnit: AudioUnit?
    private var inUnit: AudioUnit?
    private var outChannels = 2
    private let monoBuf = UnsafeMutablePointer<Float>.allocate(capacity: AudioEngine.maxFrames)
    private let rightBuf = UnsafeMutablePointer<Float>.allocate(capacity: AudioEngine.maxFrames)
    private let inScratch = UnsafeMutablePointer<Float>.allocate(capacity: AudioEngine.maxFrames)
    private let inputList = AudioBufferList.allocate(maximumBuffers: 1)
    private let ring = RingBuffer(capacity: 16384)
    private var timebase = mach_timebase_info_data_t()
    private var overloadDevice: AudioDeviceID = 0
    private var overloadListener: AudioObjectPropertyListenerBlock?

    public init(chain: FXChain = FXChain()) {
        self.chain = chain
        mach_timebase_info(&timebase)
        monoBuf.initialize(repeating: 0, count: AudioEngine.maxFrames)
        inScratch.initialize(repeating: 0, count: AudioEngine.maxFrames)
    }

    deinit {
        stop()
        monoBuf.deallocate()
        rightBuf.deallocate()
        inScratch.deallocate()
        free(inputList.unsafeMutablePointer)
    }

    public func start(_ config: EngineConfig) throws {
        stop()
        Log.info("engine start \(config)")
        let inChannels = AudioDevices.channels(config.input, kAudioObjectPropertyScopeInput)
        let devOutChannels = AudioDevices.channels(config.output, kAudioObjectPropertyScopeOutput)
        guard inChannels > 0 else { throw EngineError.noChannels("input") }
        guard devOutChannels > 0 else { throw EngineError.noChannels("output") }
        let channel = min(max(config.inputChannel, 0), inChannels - 1)
        outChannels = min(devOutChannels, 2)

        let rate = AudioDevices.sampleRate(config.output)
        if config.input != config.output, AudioDevices.sampleRate(config.input) != rate {
            guard AudioDevices.setSampleRate(config.input, rate) else {
                throw EngineError.sampleRateMismatch(AudioDevices.sampleRate(config.input), rate)
            }
        }
        sampleRate = rate
        bufferFrames = AudioDevices.setBufferFrames(config.output, config.bufferFrames)
        if config.input != config.output {
            _ = AudioDevices.setBufferFrames(config.input, config.bufferFrames)
        }
        chain.prepare(sampleRate: rate)
        resetStats()

        duplex = config.input == config.output
        do {
            if duplex {
                try startDuplex(device: config.output, channel: channel)
            } else {
                try startSplit(input: config.input, output: config.output, channel: channel)
            }
        } catch {
            Log.error("engine start failed: \(error)")
            stop()
            throw error
        }

        let inLat = AudioDevices.latencyFrames(config.input, kAudioObjectPropertyScopeInput)
        let outLat = AudioDevices.latencyFrames(config.output, kAudioObjectPropertyScopeOutput)
        let extra = duplex ? 0 : bufferFrames
        let total = inLat + outLat + 2 * bufferFrames + extra
        latencyMs = Double(total) / rate * 1000
        watchOverloads(config.output)
        running = true
        Log.info("engine running mode=\(duplex ? "duplex" : "split") rate=\(rate) buffer=\(bufferFrames) inCh=\(channel + 1)/\(inChannels) outCh=\(outChannels) inLat=\(inLat) outLat=\(outLat) roundTrip≈\(String(format: "%.2f", latencyMs))ms")
    }

    private func watchOverloads(_ device: AudioDeviceID) {
        var addr = AudioDevices.address(kAudioDeviceProcessorOverload)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.stats.overloads += 1
            Log.warn("device overload (xrun) #\(self.stats.overloads) on \(AudioDevices.name(device))")
        }
        if AudioObjectAddPropertyListenerBlock(device, &addr, DispatchQueue.main, block) == noErr {
            overloadDevice = device
            overloadListener = block
        }
    }

    private func unwatchOverloads() {
        guard let block = overloadListener else { return }
        var addr = AudioDevices.address(kAudioDeviceProcessorOverload)
        AudioObjectRemovePropertyListenerBlock(overloadDevice, &addr, DispatchQueue.main, block)
        overloadListener = nil
    }

    public func stop() {
        stopTransport()
        unwatchOverloads()
        if let u = outUnit {
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
            outUnit = nil
        }
        if let u = inUnit {
            AudioOutputUnitStop(u)
            AudioUnitUninitialize(u)
            AudioComponentInstanceDispose(u)
            inUnit = nil
        }
        if running { Log.info("engine stopped") }
        running = false
    }

    public func resetStats() {
        stats.callbacks = 0
        stats.inputPeak = 0
        stats.outputPeak = 0
        stats.underruns = 0
        stats.drops = 0
        stats.renderErrors = 0
        stats.maxRenderNs = 0
        stats.lastFrames = 0
        stats.overloads = 0
    }

    public func takeStatsLine() -> String {
        let line = String(format: "cb=%d frames=%d in=%.1fdB out=%.1fdB cpu=%.1f%% underruns=%d drops=%d overloads=%d renderErr=%d",
                          stats.callbacks, stats.lastFrames, Self.db(stats.inputPeak), Self.db(stats.outputPeak), cpuLoad * 100,
                          stats.underruns, stats.drops, stats.overloads, stats.renderErrors)
        stats.inputPeak = 0
        stats.outputPeak = 0
        stats.maxRenderNs = 0
        return line
    }

    public static func db(_ x: Float) -> Float { x > 0 ? 20 * log10f(x) : -120 }

    public var cpuLoad: Double {
        guard sampleRate > 0, stats.lastFrames > 0 else { return 0 }
        let budgetNs = Double(stats.lastFrames) / sampleRate * 1e9
        return Double(stats.maxRenderNs) / budgetNs
    }

    private func makeHAL() throws -> AudioUnit {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let comp = AudioComponentFindNext(nil, &desc) else { throw EngineError.osStatus("find HAL", -1) }
        var unit: AudioUnit?
        try check(AudioComponentInstanceNew(comp, &unit), "new HAL")
        return unit!
    }

    private func setProp<T: BitwiseCopyable>(_ unit: AudioUnit, _ prop: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: T, _ what: String) throws {
        var v = value
        try check(AudioUnitSetProperty(unit, prop, scope, element, &v, UInt32(MemoryLayout<T>.size)), what)
    }

    private func floatFormat(channels: Int) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
                                    mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
                                    mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: UInt32(channels),
                                    mBitsPerChannel: 32, mReserved: 0)
    }

    private func configureInput(_ unit: AudioUnit, channel: Int) throws {
        try setProp(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, floatFormat(channels: 1), "input format")
        try setProp(unit, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1, Int32(channel), "input channel map")
    }

    private func configureOutput(_ unit: AudioUnit) throws {
        try setProp(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, floatFormat(channels: outChannels), "output format")
        let cb = AURenderCallbackStruct(inputProc: outputRender, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try setProp(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, cb, "render callback")
    }

    private func startDuplex(device: AudioDeviceID, channel: Int) throws {
        let unit = try makeHAL()
        outUnit = unit
        try setProp(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1), "enable input")
        try setProp(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device, "set device")
        try configureInput(unit, channel: channel)
        try setProp(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, UInt32(AudioEngine.maxFrames), "max frames")
        try configureOutput(unit)
        try check(AudioUnitInitialize(unit), "initialize")
        try check(AudioOutputUnitStart(unit), "start")
    }

    private func startSplit(input: AudioDeviceID, output: AudioDeviceID, channel: Int) throws {
        ring.reset()
        let iu = try makeHAL()
        inUnit = iu
        try setProp(iu, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1), "enable input")
        try setProp(iu, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(0), "disable output on input unit")
        try setProp(iu, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, input, "set input device")
        try configureInput(iu, channel: channel)
        try setProp(iu, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, UInt32(AudioEngine.maxFrames), "input max frames")
        let cb = AURenderCallbackStruct(inputProc: inputArrived, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try setProp(iu, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, cb, "input callback")

        let ou = try makeHAL()
        outUnit = ou
        try setProp(ou, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, output, "set output device")
        try setProp(ou, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, UInt32(AudioEngine.maxFrames), "output max frames")
        try configureOutput(ou)

        try check(AudioUnitInitialize(iu), "initialize input")
        try check(AudioUnitInitialize(ou), "initialize output")
        try check(AudioOutputUnitStart(iu), "start input")
        try check(AudioOutputUnitStart(ou), "start output")
    }

    private func pullInput(_ unit: AudioUnit, _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ ts: UnsafePointer<AudioTimeStamp>,
                           _ frames: UInt32, into dst: UnsafeMutablePointer<Float>) -> Bool {
        inputList[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 4, mData: UnsafeMutableRawPointer(dst))
        let status = AudioUnitRender(unit, flags, ts, 1, frames, inputList.unsafeMutablePointer)
        if status != noErr {
            stats.renderErrors += 1
            dst.update(repeating: 0, count: Int(frames))
            return false
        }
        return true
    }

    fileprivate func onInput(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ ts: UnsafePointer<AudioTimeStamp>, _ frames: UInt32) -> OSStatus {
        guard let iu = inUnit, Int(frames) <= AudioEngine.maxFrames else { return noErr }
        if pullInput(iu, flags, ts, frames, into: inScratch) {
            if ring.write(inScratch, count: Int(frames)) < Int(frames) { stats.drops += 1 }
        }
        return noErr
    }

    fileprivate func onRender(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ ts: UnsafePointer<AudioTimeStamp>,
                              _ frames: UInt32, _ ioData: UnsafeMutablePointer<AudioBufferList>?) -> OSStatus {
        let t0 = mach_absolute_time()
        let n = Int(frames)
        guard let ioData, n <= AudioEngine.maxFrames else { return noErr }

        if duplex {
            if let u = outUnit { _ = pullInput(u, flags, ts, frames, into: monoBuf) }
        } else {
            let avail = ring.available
            let maxLag = n + bufferFrames * 2
            if avail > maxLag {
                ring.skip(avail - n - bufferFrames)
                stats.drops += 1
            }
            let got = ring.read(monoBuf, count: n)
            if got < n {
                (monoBuf + got).update(repeating: 0, count: n - got)
                stats.underruns += 1
            }
        }

        let host = ts.pointee.mFlags.contains(.hostTimeValid) ? ts.pointee.mHostTime : t0
        let stereo = process(monoBuf, right: rightBuf, count: n, host: host)
        let out = UnsafeMutableAudioBufferListPointer(ioData)
        for (channel, b) in out.enumerated() {
            guard let d = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let frames = min(n, Int(b.mDataByteSize) / 4)
            if stereo && out.count == 1 {
                for i in 0..<frames { d[i] = (monoBuf[i] + rightBuf[i]) * 0.5 }
            } else {
                d.update(from: stereo && channel == 1 ? rightBuf : monoBuf, count: frames)
            }
        }

        stats.callbacks += 1
        stats.lastFrames = n
        let ns = (mach_absolute_time() - t0) * UInt64(timebase.numer) / UInt64(timebase.denom)
        if ns > stats.maxRenderNs { stats.maxRenderNs = ns }
        return noErr
    }

    func process(_ mono: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>,
                 count: Int, host: UInt64) -> Bool {
        stats.inputPeak = max(stats.inputPeak, peak(mono, count: count))
        var stereo = false
        if routed.load(ordering: .sequentiallyConsistent) {
            renderingRoute.store(true, ordering: .sequentiallyConsistent)
            defer { renderingRoute.store(false, ordering: .sequentiallyConsistent) }
            if routed.load(ordering: .sequentiallyConsistent), let route {
                switch route {
                case .record(let dry):
                    if !dry { monitor(mono, count: count) }
                    let time = Double(AudioConvertHostTimeToNanos(host)) * 1e-9
                    recordingOrigin.store(time - Double(recordingFrame) / chain.sampleRate, ordering: .releasing)
                    let written = recordTap.write(mono, count: count)
                    recordingFrame += written
                    recordDrops += count - written
                    if dry { monitor(mono, count: count) }
                case .loop(let loop):
                    stereo = loop.render(mono, right: right, count: count, chain: chain)
                }
            } else {
                monitor(mono, count: count)
            }
        } else {
            monitor(mono, count: count)
        }
        stats.outputPeak = max(stats.outputPeak, peak(mono, count: count))
        if stereo { stats.outputPeak = max(stats.outputPeak, peak(right, count: count)) }
        return stereo
    }

    private func monitor(_ mono: UnsafeMutablePointer<Float>, count: Int) {
        if tuning {
            _ = tunerTap.write(mono, count: count)
            mono.update(repeating: 0, count: count)
        } else {
            chain.process(mono, count: count)
        }
    }

    private func check(_ status: OSStatus, _ what: String) throws {
        if status != noErr { throw EngineError.osStatus(what, status) }
    }
}

private let outputRender: AURenderCallback = { refCon, flags, ts, _, frames, ioData in
    Unmanaged<AudioEngine>.fromOpaque(refCon).takeUnretainedValue().onRender(flags, ts, frames, ioData)
}

private let inputArrived: AURenderCallback = { refCon, flags, ts, _, frames, _ in
    Unmanaged<AudioEngine>.fromOpaque(refCon).takeUnretainedValue().onInput(flags, ts, frames)
}
