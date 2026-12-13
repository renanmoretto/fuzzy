import CoreAudio
import FXCore
import SwiftUI

struct Meter: View {
    let label: String
    let db: Float

    var body: some View {
        HStack {
            Text(label).frame(width: 30, alignment: .leading)
            GeometryReader { g in
                let frac = CGFloat(max(0, min(1, (db + 60) / 60)))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.gray.opacity(0.2))
                    Rectangle().fill(db > -1 ? Color.red : db > -12 ? Color.yellow : Color.green).frame(width: g.size.width * frac)
                }
            }
            .frame(height: 10)
            Text(db <= -119 ? "-inf" : String(format: "%.0f dB", db)).monospacedDigit().frame(width: 60, alignment: .trailing)
        }
    }
}

struct Knob: View {
    let label: String
    let value: Binding<Float>
    let range: ClosedRange<Float>
    let format: String

    var body: some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue)).monospacedDigit().frame(width: 70, alignment: .trailing)
        }
    }
}

struct Pedal<Content: View>: View {
    let title: String
    let enabled: Binding<Bool>
    @ViewBuilder let content: Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: enabled) { Text(title).bold() }
                content.disabled(!enabled.wrappedValue).opacity(enabled.wrappedValue ? 1 : 0.5)
            }
            .padding(4)
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let c = model.chain
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Picker("Input", selection: $model.inputID) {
                        ForEach(model.inputDevices) { Text($0.name).tag($0.id) }
                    }
                    Picker("Ch", selection: $model.inputChannel) {
                        ForEach(0..<model.inputChannelCount, id: \.self) { Text("\($0 + 1)").tag($0) }
                    }
                    .frame(width: 80)
                }
                HStack {
                    Picker("Output", selection: $model.outputID) {
                        ForEach(model.outputDevices) { Text($0.name).tag($0.id) }
                    }
                    Picker("Buffer", selection: $model.bufferFrames) {
                        ForEach(AppModel.bufferSizes, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .frame(width: 140)
                }
                HStack {
                    Button(model.running ? "Stop" : "Start") { model.running ? model.stop() : model.start() }
                        .keyboardShortcut(.space, modifiers: [])
                    Button("Rescan") { model.refreshDevices() }
                    Toggle("Bypass", isOn: model.toggle({ c.bypass }, { c.bypass = $0 }, "bypass"))
                    Spacer()
                    Text(String(format: "CPU %.0f%%", model.cpu * 100)).monospacedDigit()
                    Text("Glitches \(model.problems)").monospacedDigit().foregroundColor(model.problems > 0 ? .orange : .secondary)
                }
                Text(model.status).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                Meter(label: "In", db: model.inputLevel)
                Meter(label: "Out", db: model.outputLevel)

                Pedal(title: "Noise Gate", enabled: model.toggle({ c.gate.enabled }, { c.gate.enabled = $0 }, "gate")) {
                    Knob(label: "Threshold", value: model.binding({ c.gate.thresholdDB }, { c.gate.thresholdDB = $0 }), range: -90...(-20), format: "%.0f dB")
                }
                Pedal(title: "Overdrive", enabled: model.toggle({ c.drive.enabled }, { c.drive.enabled = $0 }, "drive")) {
                    Knob(label: "Drive", value: model.binding({ c.drive.drive }, { c.drive.drive = $0 }), range: 0...1, format: "%.2f")
                    Knob(label: "Tone", value: model.binding({ c.drive.tone }, { c.drive.tone = $0 }), range: 0...1, format: "%.2f")
                    Knob(label: "Level", value: model.binding({ c.drive.level }, { c.drive.level = $0 }), range: 0...1, format: "%.2f")
                }
                Pedal(title: "Delay", enabled: model.toggle({ c.delay.enabled }, { c.delay.enabled = $0 }, "delay")) {
                    Knob(label: "Time", value: model.binding({ c.delay.timeMs }, { c.delay.timeMs = $0 }), range: 20...1500, format: "%.0f ms")
                    Knob(label: "Feedback", value: model.binding({ c.delay.feedback }, { c.delay.feedback = $0 }), range: 0...0.9, format: "%.2f")
                    Knob(label: "Mix", value: model.binding({ c.delay.mix }, { c.delay.mix = $0 }), range: 0...1, format: "%.2f")
                }
                Pedal(title: "Reverb", enabled: model.toggle({ c.reverb.enabled }, { c.reverb.enabled = $0 }, "reverb")) {
                    Knob(label: "Size", value: model.binding({ c.reverb.size }, { c.reverb.size = $0 }), range: 0...1, format: "%.2f")
                    Knob(label: "Damp", value: model.binding({ c.reverb.damp }, { c.reverb.damp = $0 }), range: 0...1, format: "%.2f")
                    Knob(label: "Mix", value: model.binding({ c.reverb.mix }, { c.reverb.mix = $0 }), range: 0...1, format: "%.2f")
                }
                Pedal(title: "Volume", enabled: model.toggle({ c.volume.enabled }, { c.volume.enabled = $0 }, "volume")) {
                    Knob(label: "Master", value: model.binding({ c.volume.db }, { c.volume.db = $0 }), range: -40...12, format: "%.1f dB")
                }
            }
            .padding(14)
        }
        .frame(minWidth: 560, minHeight: 640)
    }
}
