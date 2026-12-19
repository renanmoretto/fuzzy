import AppKit
import Combine
import CoreAudio
import FuzzyCore
import Foundation
import SwiftUI

let args = CommandLine.arguments
Log.info("Fuzzy launch args=\(args.dropFirst().joined(separator: " ")) log=\(Log.fileURL.path)")
Storage.migrateFromFXHub()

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
    let rig = Rig(chain: engine.chain)
    let prefix = value("--preset")?.lowercased() ?? "srv"
    // Keep the original SRV shortcut even when another SRV template sorts first.
    let preset = prefix == "srv" ? Templates.srv : Templates.builtIn.first {
        $0.name.lowercased().hasPrefix(prefix)
    } ?? Templates.srv
    rig.load(preset)
    for s in rig.slots { s.pedal.enabled = args.contains("--all-on") || s.pedal.enabled }
    engine.chain.master.db = Float(value("--volume") ?? "-60") ?? -60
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Fuzzy"
        window.contentView = NSHostingView(rootView: ContentView(model: model))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.boot()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private var pendingExport: AnyCancellable?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.exporting else { return .terminateNow }
        pendingExport = model.$exporting.first(where: { !$0 }).receive(on: DispatchQueue.main).sink { _ in
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
        Log.info("Fuzzy quit")
        Log.flush()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
