import CoreAudio
import FXCore
import Foundation

let args = CommandLine.arguments
Log.info("FXHub launch args=\(args.dropFirst().joined(separator: " ")) log=\(Log.fileURL.path)")

func value(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

if args.contains("--list") {
    for d in AudioDevices.all() {
        print("\(d.id)\t\(d.name)\tin=\(d.inputChannels)\tout=\(d.outputChannels)\trate=\(d.sampleRate)\tbuffer=\(AudioDevices.bufferFrames(d.id)) range=\(AudioDevices.bufferFrameRange(d.id))")
    }
    exit(0)
}

if args.contains("--headless") {
    let seconds = Double(value("--headless") ?? "5") ?? 5
    let input = value("--in").flatMap { AudioDeviceID($0) } ?? AudioDevices.defaultInput()
    let output = value("--out").flatMap { AudioDeviceID($0) } ?? AudioDevices.defaultOutput()
    let buffer = value("--buffer").flatMap { Int($0) } ?? 64
    let engine = AudioEngine()
    engine.chain.volume.db = Float(value("--volume") ?? "-60") ?? -60
    do {
        try engine.start(EngineConfig(input: input, output: output, bufferFrames: buffer))
    } catch {
        Log.error("headless start failed: \(error)")
        Log.flush()
        exit(1)
    }
    let start = Date()
    while Date().timeIntervalSince(start) < seconds {
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        Log.info("stats \(engine.takeStatsLine())")
    }
    engine.stop()
    Log.flush()
    exit(0)
}

print("UI not implemented yet")
