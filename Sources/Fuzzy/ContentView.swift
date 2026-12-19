import CoreAudio
import FuzzyCore
import SwiftUI
import UniformTypeIdentifiers

extension PedalKind {
    var color: Color {
        switch self {
        case .wah: return Theme.rgb(0x6B3FA0)
        case .fuzz: return Theme.rgb(0xB3261E)
        case .screamer: return Theme.rgb(0x2E7D46)
        case .overdrive: return Theme.rgb(0xC98A0B)
        case .vibe: return Theme.rgb(0x4F3D86)
        case .rotary: return Theme.rgb(0x8A2A3C)
        case .feedback: return Theme.rgb(0xC4521A)
        case .delay: return Theme.rgb(0x137A80)
        case .spring: return Theme.rgb(0x7A5A36)
        case .reverb: return Theme.rgb(0x2F5AA8)
        case .gate: return Theme.rgb(0x5C6066)
        case .volume: return Theme.rgb(0x4A4E55)
        case .amp: return Theme.rgb(0x2B2B2B)
        case .cabinet: return Theme.rgb(0x6B4A2E)
        }
    }
}

struct MeterBar: View {
    let label: String
    let db: Float

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize().frame(width: 24, alignment: .leading)
            GeometryReader { g in
                let frac = CGFloat(max(0, min(1, (db + 60) / 60)))
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.ink.opacity(0.12))
                    Capsule().fill(db > -1 ? Color.red : db > -12 ? Color.yellow : Color.green).frame(width: g.size.width * frac)
                }
            }
            .frame(width: 110, height: 6)
        }
    }
}

struct MeterStack: View {
    @ObservedObject var meters: Meters

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MeterBar(label: "IN", db: meters.input)
            MeterBar(label: "OUT", db: meters.output)
        }
    }
}

struct HealthText: View {
    @ObservedObject var meters: Meters

    var body: some View {
        HStack(spacing: 12) {
            Text(String(format: "CPU %.0f%%", meters.cpu * 100))
            Text("Glitches \(meters.problems)").foregroundStyle(meters.problems > 0 ? Color.orange : Color.secondary)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}

enum BoardMetrics {
    static let cardWidth: CGFloat = 176
    static let cardHeight: CGFloat = 262
    static let gap: CGFloat = 22
    static let addWidth: CGFloat = 84
    static let ampHeight: CGFloat = 104
    static let ampMinWidth: CGFloat = 910
    static let pad: CGFloat = 24
    static let minScale: CGFloat = 0.72
    static let maxScale: CGFloat = 2.2

    static func scale(pedals: Int, size: CGSize) -> (scale: CGFloat, scrolls: Bool) {
        let rowWidth = CGFloat(pedals) * (cardWidth + gap) + addWidth
        let fitW = (size.width - 2 * pad) / rowWidth
        let fitH = (size.height - 3 * pad) / (cardHeight + ampHeight)
        let s = max(minScale, min(maxScale, fitW, fitH))
        return (s, rowWidth * s > size.width - 2 * pad + 0.5)
    }
}

struct Connector: View {
    @Environment(\.boardScale) private var s

    var body: some View {
        Rectangle().fill(Theme.ink).frame(width: BoardMetrics.gap * s, height: 2 * s)
    }
}

struct FlatCard: ViewModifier {
    @Environment(\.boardScale) private var s

    func body(content: Content) -> some View {
        content
            .background(Theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 6 * s))
            .overlay(RoundedRectangle(cornerRadius: 6 * s).strokeBorder(Theme.ink, lineWidth: Theme.line))
    }
}

struct PedalCard: View {
    @ObservedObject var model: AppModel
    let slot: Rig.Slot
    let index: Int
    let count: Int
    @Environment(\.boardScale) private var s
    @State private var hovering = false

    var body: some View {
        let pedal = slot.pedal
        let knobs = pedal.params.filter { if case .choice = $0.style { return false } else { return true } }
        let choices = pedal.params.filter { if case .choice = $0.style { return true } else { return false } }
        VStack(spacing: 0) {
            header
            VStack(spacing: 0) {
                VStack(spacing: 10 * s) {
                    ForEach(knobs, id: \.key) { p in
                        ParamControl(model: model, pedal: pedal, param: p, color: slot.kind.color)
                    }
                }
                .padding(.top, 14 * s)
                ForEach(choices, id: \.key) { p in
                    ParamControl(model: model, pedal: pedal, param: p, color: slot.kind.color)
                        .padding(.top, 12 * s)
                }
            }
            .padding(.horizontal, 12 * s)
            .saturation(pedal.enabled ? 1 : 0)
            .opacity(pedal.enabled ? 1 : 0.55)
            Spacer(minLength: 0)
            footer
        }
        .frame(width: BoardMetrics.cardWidth * s, height: BoardMetrics.cardHeight * s)
        .modifier(FlatCard())
        .onHover { hovering = $0 }
        .contextMenu {
            Button(pedal.enabled ? "Turn Off" : "Turn On") { model.setEnabled(pedal, !pedal.enabled) }
            Button("Move Left") { model.move(slot.id, by: -1) }.disabled(index == 0)
            Button("Move Right") { model.move(slot.id, by: 1) }.disabled(index == count - 1)
            Button("Reset Knobs") { model.reset(pedal) }
            Divider()
            Button("Remove", role: .destructive) { model.remove(slot.id) }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let str = items.first, let id = UUID(uuidString: str), id != slot.id else { return false }
            Log.info("pedal drop \(str) onto index \(index)")
            model.move(id, to: index)
            return true
        }
    }

    private var header: some View {
        let pedal = slot.pedal
        return HStack(spacing: 6 * s) {
            Text(slot.kind.title.uppercased())
                .font(Theme.mono(12 * s, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4 * s)
            Circle()
                .fill(pedal.enabled ? Color.white : Color.white.opacity(0.3))
                .frame(width: 8 * s, height: 8 * s)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10 * s)
        .frame(height: 32 * s)
        .background(slot.kind.color.saturation(pedal.enabled ? 1 : 0.15))
        .contentShape(Rectangle())
        .draggable(slot.id.uuidString)
        .help("Drag the title to reorder")
    }

    private var footer: some View {
        let pedal = slot.pedal
        return HStack(spacing: 8 * s) {
            Group {
                Button { model.move(slot.id, by: -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(index == 0).help("Move left").accessibilityLabel("Move left")
                Button { model.move(slot.id, by: 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(index == count - 1).help("Move right").accessibilityLabel("Move right")
            }
            .frame(width: 14 * s)
            Spacer(minLength: 0)
            OnButton(on: pedal.enabled) { model.setEnabled(pedal, !pedal.enabled) }
            Spacer(minLength: 0)
            Group {
                Button { model.reset(pedal) } label: { Image(systemName: "arrow.counterclockwise") }
                    .help("Reset knobs").accessibilityLabel("Reset knobs")
                Button { model.remove(slot.id) } label: { Image(systemName: "trash") }
                    .help("Remove pedal").accessibilityLabel("Remove pedal")
            }
            .frame(width: 14 * s)
        }
        .buttonStyle(.plain)
        .font(.system(size: 11 * s, weight: .medium))
        .foregroundStyle(Theme.ink.opacity(hovering ? 0.9 : 0.35))
        .padding(.horizontal, 12 * s)
        .padding(.bottom, 12 * s)
    }
}

struct AddPedalButton: View {
    @ObservedObject var model: AppModel
    @Environment(\.boardScale) private var s
    @State private var hovering = false

    var body: some View {
        Button {
            Log.info("add pedal menu opened")
            PopMenu.show(PedalKind.boardKinds.map { kind in (kind.title, kind.color, { model.add(kind) }) })
        } label: {
            VStack(spacing: 2 * s) {
                Text("+ Add")
                Text("pedal")
            }
            .font(Theme.mono(12 * s))
            .foregroundStyle(Theme.ink)
            .frame(width: BoardMetrics.addWidth * s, height: 52 * s)
            .background(RoundedRectangle(cornerRadius: 8 * s).fill(hovering ? Theme.panel : Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 8 * s).strokeBorder(Theme.ink, style: StrokeStyle(lineWidth: Theme.line, dash: [4 * s, 3 * s])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Add a pedal to the end of the chain")
    }
}

private struct CabinetMicControl: View {
    @ObservedObject var model: AppModel
    let cabinet: Cabinet
    @Environment(\.boardScale) private var s
    @State private var showing = false

    var body: some View {
        let params = cabinet.micParams
        let mic = params[0]
        Button { showing.toggle() } label: {
            HStack(spacing: 5 * s) {
                Image(systemName: "mic")
                Text("Mic · \(mic.display)")
                Image(systemName: "chevron.up")
            }
            .font(Theme.mono(11 * s, .medium))
            .frame(width: 134 * s, height: 26 * s)
            .foregroundStyle(mic.value == 0 ? Theme.ink : Theme.panel)
            .background(mic.value == 0 ? Theme.field : Theme.ink)
            .overlay(RoundedRectangle(cornerRadius: 2 * s).strokeBorder(Theme.ink, lineWidth: Theme.line))
        }
        .buttonStyle(.plain)
        .help("Choose a virtual microphone and move it across or away from the speaker")
        .popover(isPresented: $showing, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 14) {
                ParamControl(model: model, pedal: cabinet, param: mic, color: Theme.ink)
                ForEach(params.dropFirst(), id: \.key) { p in
                    VStack(spacing: 1) {
                        ParamControl(model: model, pedal: cabinet, param: p, color: Theme.ink)
                        HStack {
                            Text(p.key == "position" ? "Center" : "Close")
                            Spacer()
                            Text(p.key == "position" ? "Edge" : "Room")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .disabled(mic.value == 0)
                    .opacity(mic.value == 0 ? 0.45 : 1)
                }
            }
            .environment(\.boardScale, 1)
            .padding(18)
            .frame(width: 300)
            .background(Theme.panel)
        }
    }
}

struct AmpPanel: View {
    @ObservedObject var model: AppModel
    let pedal: Pedal
    let kind: PedalKind
    var segmentWidth: CGFloat = 78
    @Environment(\.boardScale) private var s

    var body: some View {
        let params = (pedal as? Cabinet)?.cabinetParams ?? pedal.params
        let knobs = params.filter { if case .choice = $0.style { return false } else { return true } }
        let choices = params.filter { if case .choice = $0.style { return true } else { return false } }
        VStack(alignment: .leading, spacing: 12 * s) {
            HStack(spacing: 12 * s) {
                Text(kind.title.uppercased())
                    .font(Theme.mono(13 * s, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .fixedSize()
                ForEach(choices, id: \.key) { p in
                    if case .choice(let names) = p.style {
                        Segmented(param: p, names: names, onChange: { model.set(p, $0) }, onCommit: { model.committed(pedal, p) }, showLabel: false)
                            .frame(width: CGFloat(names.count) * segmentWidth * s)
                    }
                }
                Spacer(minLength: 0)
                OnButton(on: pedal.enabled) { model.setEnabled(pedal, !pedal.enabled) }
            }
            HStack(spacing: 18 * s) {
                ForEach(knobs, id: \.key) { p in
                    ParamControl(model: model, pedal: pedal, param: p, color: Theme.ink)
                }
                if let cabinet = pedal as? Cabinet {
                    CabinetMicControl(model: model, cabinet: cabinet)
                }
            }
            .opacity(pedal.enabled ? 1 : 0.45)
        }
        .padding(14 * s)
        .frame(height: BoardMetrics.ampHeight * s)
        .modifier(FlatCard())
        .contextMenu { Button("Reset Knobs") { model.reset(pedal) } }
    }
}

struct TunerView: View {
    @ObservedObject var tuner: TunerModel
    let running: Bool

    var body: some View {
        let r = tuner.reading
        let cents = r?.cents ?? 0
        let inTune = r != nil && abs(cents) < 3
        let color: Color = r == nil ? .secondary : inTune ? .green : abs(cents) < 15 ? .yellow : .orange
        VStack(spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(r?.note ?? "–").font(.system(size: 120, weight: .bold, design: .rounded)).foregroundStyle(color)
                Text(r.map { "\($0.octave)" } ?? "").font(.system(size: 36, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                let w = g.size.width
                ZStack {
                    ForEach(-5...5, id: \.self) { i in
                        Rectangle()
                            .fill(i == 0 ? Theme.green : Theme.ink.opacity(0.35))
                            .frame(width: i == 0 ? 3 : 1.5, height: i == 0 ? 36 : i % 5 == 0 ? 26 : 16)
                            .position(x: w / 2 + CGFloat(i) * w / 10, y: 20)
                    }
                    if r != nil {
                        Capsule()
                            .fill(color)
                            .frame(width: 6, height: 40)
                            .shadow(color: color, radius: 6)
                            .position(x: w / 2 + CGFloat(max(-50, min(50, cents))) / 50 * w / 2, y: 20)
                            .animation(.easeOut(duration: 0.08), value: cents)
                    }
                }
            }
            .frame(width: 520, height: 40)
            HStack(spacing: 30) {
                Text("♭").font(.title2)
                Text(r.map { String(format: "%+.0f cents", $0.cents) } ?? (running ? "Play a single string" : "Start audio to tune"))
                    .font(.title3.monospacedDigit())
                Text("♯").font(.title2)
            }
            .foregroundStyle(.secondary)
            Text(r.map { String(format: "%.1f Hz  •  A4 = 440 Hz  •  output muted", $0.frequency) } ?? "A4 = 440 Hz  •  output muted")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DeviceBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "guitars").foregroundStyle(model.inputIsInterface ? Color.green : Color.secondary)
                .help(model.inputIsInterface ? "Audio interface connected" : "No audio interface")
            Picker("Input", selection: $model.inputID) {
                ForEach(model.inputDevices) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 170)
            .accessibilityLabel("Input device")
            if model.inputChannelCount > 1 {
                Picker("Channel", selection: $model.inputChannel) {
                    ForEach(0..<model.inputChannelCount, id: \.self) { Text("Ch \($0 + 1)").tag($0) }
                }
                .labelsHidden()
                .frame(width: 64)
                .accessibilityLabel("Input channel")
            }
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            Image(systemName: "headphones").foregroundStyle(.secondary)
            Picker("Output", selection: $model.outputID) {
                ForEach(model.outputDevices) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 170)
            .accessibilityLabel("Output device")
            Text(model.running ? model.status : "Audio stopped. Press Space or the power button.")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                .padding(.leading, 6)
            Spacer(minLength: 8)
            Toggle(isOn: $model.reampOpen) {
                Label("Reamp", systemImage: "waveform")
            }
            .toggleStyle(.button)
            .fixedSize()
            .disabled(model.tuning || model.recorder != nil)
            .help("Record a dry take and loop it through your board")
            HealthText(meters: model.meters)
            if model.bypass { Text("BYPASSED").font(.caption.bold()).foregroundStyle(.orange) }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
        .background(Theme.panel)
    }
}

struct SettingsPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Picker("Buffer", selection: $model.bufferFrames) {
                ForEach(AppModel.bufferSizes, id: \.self) { Text("\($0) samples").tag($0) }
            }
            Toggle("Bypass all effects", isOn: Binding(get: { model.bypass }, set: { model.bypass = $0 }))
            HStack {
                Button("Rescan devices") { model.refreshDevices() }
                Spacer()
                HealthText(meters: model.meters)
            }
            Text(model.status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
        .frame(width: 420)
    }
}

enum NameSheet: String, Identifiable {
    case saveAs, rename
    var id: String { rawValue }
}

struct TemplateMenu: View {
    @ObservedObject var model: AppModel
    let select: (Preset) -> Void
    let save: () -> Void
    let open: (NameSheet) -> Void
    @Binding var confirmDelete: Bool

    var body: some View {
        let modified = model.isModified
        Menu {
            Section("Templates") {
                ForEach(model.presets.filter(\.builtIn)) { item($0) }
            }
            let mine = model.presets.filter { !$0.builtIn }
            Section("My Templates") {
                if mine.isEmpty {
                    Text("None yet. Tweak a template and press Save.")
                } else {
                    ForEach(mine) { item($0) }
                }
            }
            Divider()
            Button(model.current.builtIn ? "Save as My Template…  ⌘S" : "Save  ⌘S", action: save).disabled(!modified)
            Button("Save As New…  ⇧⌘S") { open(.saveAs) }
            Button("Rename…") { open(.rename) }.disabled(model.current.builtIn)
            Button("Revert Changes") { model.reloadCurrent() }.disabled(!modified)
            Button("Delete Template…") { confirmDelete = true }.disabled(model.current.builtIn)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                Text(model.current.name).fontWeight(.semibold)
            }
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Pick a template, or save the current board")
    }

    @ViewBuilder
    private func item(_ p: Preset) -> some View {
        Button { select(p) } label: {
            if p.id == model.current.id {
                Label(p.name, systemImage: "checkmark")
            } else {
                Text(p.name)
            }
        }
    }
}

struct RecordButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject var meters: Meters
    @State private var showOptions = false

    var body: some View {
        let on = model.recorder != nil
        HStack(spacing: 6) {
            Button { model.toggleRecording() } label: {
                Image(systemName: on ? "stop.circle.fill" : "record.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(on ? Color.red : model.running ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(!model.running || model.loop != nil || model.loadingTake || model.tuning)
            .keyboardShortcut("r", modifiers: [])
            .help(model.running ? (on ? "Stop recording (R)" : "Record to ~/Music/Fuzzy (R)") : "Start audio to record")
            .accessibilityLabel(on ? "Stop recording" : "Record")
            Button { showOptions.toggle() } label: {
                Image(systemName: model.includeMacAudio ? "speaker.wave.2.circle.fill" : "chevron.down")
                    .font(.system(size: model.includeMacAudio ? 16 : 10, weight: .semibold))
                    .foregroundStyle(model.includeMacAudio ? (on && !meters.macAudioDetected ? Color.orange : Color.accentColor) : Color.secondary)
                    .frame(width: 16, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.includeMacAudio ? "Recording options • Guitar + Mac audio" : "Recording options • Guitar only")
            .accessibilityLabel("Recording options")
            .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Recording").font(.headline)
                    Toggle("Include Mac Audio", isOn: $model.includeMacAudio)
                        .disabled(on)
                    Text("Record includes Mac sound in the mix. Record Dry saves it separately for loop playback. Both capture notifications too.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.includeMacAudio {
                        HStack {
                            Slider(value: $model.macAudioDB, in: -30...0, step: 1) { Text("Mac level") }
                                .disabled(on)
                            Text(String(format: "%.0f dB", model.macAudioDB)).monospacedDigit()
                        }
                        Text("Sets the mix level for recordings and loop playback.").font(.caption).foregroundStyle(.secondary)
                        if on {
                            Label(meters.macAudioDetected ? "Mac audio detected" : "Waiting for Mac audio",
                                  systemImage: meters.macAudioDetected ? "checkmark.circle" : "waveform")
                                .foregroundStyle(meters.macAudioDetected ? Color.green : Color.orange)
                        }
                    }
                }
                .padding(16).frame(width: 300)
            }
            if on {
                Text(String(format: "%d:%02d", Int(meters.recordSeconds) / 60, Int(meters.recordSeconds) % 60))
                    .font(.caption.monospacedDigit().bold()).foregroundStyle(.red)
            } else if model.lastRecording != nil {
                Button { model.revealLastRecording() } label: { Image(systemName: "folder") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Show last recording in Finder")
                    .accessibilityLabel("Show last recording")
            }
        }
        .alert("Recording", isPresented: Binding(get: { model.recordingWarning != nil }, set: {
            if !$0 { model.recordingWarning = nil }
        })) {
            Button("OK") { model.recordingWarning = nil }
        } message: {
            Text(model.recordingWarning ?? "")
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var showSettings = false
    @State private var nameSheet: NameSheet?
    @State private var confirmDelete = false
    @State private var newName = ""
    @State private var pendingSwitch: Preset?
    @State private var showUnsaved = false
    @AppStorage("darkTheme") private var darkTheme = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            DeviceBar(model: model)
            Rectangle().fill(Theme.ink).frame(height: Theme.line)
            if model.tuning {
                TunerView(tuner: model.tunerModel, running: model.running)
            } else {
                if model.reampOpen {
                    ReampPanel(model: model, meters: model.meters)
                    Divider()
                }
                board
            }
        }
        .frame(minWidth: 980, minHeight: 680)
        .background(Theme.background)
        .preferredColorScheme(darkTheme ? .dark : .light)
        .sheet(item: $nameSheet, onDismiss: { pendingSwitch = nil }) { nameSheetView($0) }
        .confirmationDialog("Delete \"\(model.current.name)\"?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { model.deleteCurrent() }
        }
        .alert("Save changes to \"\(model.current.name)\"?", isPresented: $showUnsaved) {
            Button(model.current.builtIn ? "Save as My Template…" : "Save") { saveThenSwitch() }
            Button("Don't Save", role: .destructive) { switchNow() }
            Button("Cancel", role: .cancel) { pendingSwitch = nil }
        } message: {
            Text("Your knob and pedal changes will be lost if you don't save them.")
        }
    }

    private func select(_ p: Preset) {
        guard model.isModified else {
            model.load(p)
            return
        }
        pendingSwitch = p
        showUnsaved = true
    }

    private func switchNow() {
        if let p = pendingSwitch { model.load(p) }
        pendingSwitch = nil
    }

    private func saveThenSwitch() {
        if model.current.builtIn {
            nameSheet = .saveAs
        } else {
            model.saveCurrent()
            switchNow()
        }
    }

    private func saveTapped() {
        guard model.isModified else { return }
        if model.current.builtIn {
            nameSheet = .saveAs
        } else {
            model.saveCurrent()
        }
    }

    private var editedControls: some View {
        HStack(spacing: 6) {
            Text("Edited").font(.caption2.bold()).foregroundStyle(.orange)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().stroke(Color.orange.opacity(0.6)))
            Button(model.current.builtIn ? "Save…" : "Save", action: saveTapped)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help(model.current.builtIn ? "Save as your own template (⌘S)" : "Save changes (⌘S)")
            Button { model.reloadCurrent() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Revert to saved")
                .accessibilityLabel("Revert changes")
        }
    }

    private var shortcuts: some View {
        ZStack {
            Button("", action: saveTapped).keyboardShortcut("s", modifiers: .command)
            Button("") { nameSheet = .saveAs }.keyboardShortcut("s", modifiers: [.command, .shift])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { model.running ? model.stop() : model.start() } label: {
                Image(systemName: "power")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(model.running ? Color.white : Theme.ink)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(model.running ? Theme.green : Theme.field))
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.line))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help(model.running ? "Stop audio (Space)" : "Start audio (Space)")
            .accessibilityLabel(model.running ? "Stop audio" : "Start audio")

            TemplateMenu(model: model, select: select, save: saveTapped, open: { nameSheet = $0 }, confirmDelete: $confirmDelete)
                .background(shortcuts)

            if model.isModified { editedControls }

            Spacer()

            RecordButton(model: model, meters: model.meters)

            Toggle(isOn: $model.tuning) {
                Label("Tuner", systemImage: "tuningfork")
            }
            .toggleStyle(.button)
            .disabled(model.recorder != nil)
            .keyboardShortcut("t", modifiers: [])
            .help("Tuner (T). Mutes output while open.")

            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.masterDB }, set: { model.masterDB = $0 }), in: -40...6) { editing in
                    if !editing { Log.info("master volume \(String(format: "%.1f", model.masterDB)) dB") }
                }
                .frame(width: 90)
                .accessibilityLabel("Master volume")
                Text(String(format: "%+.0f dB", model.masterDB)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44)
            }

            MeterStack(meters: model.meters)

            Button {
                darkTheme.toggle()
                Log.info("theme -> \(darkTheme ? "dark" : "light")")
            } label: { Image(systemName: darkTheme ? "sun.max.fill" : "moon.fill") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(darkTheme ? "Light theme" : "Dark theme")
                .accessibilityLabel(darkTheme ? "Switch to light theme" : "Switch to dark theme")

            Button { showSettings.toggle() } label: { Image(systemName: "gearshape.fill") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Buffer, bypass and device rescan")
                .accessibilityLabel("Audio settings")
                .popover(isPresented: $showSettings, arrowEdge: .bottom) { SettingsPanel(model: model) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.panel)
    }

    private var board: some View {
        GeometryReader { geo in
            let slots = model.rig.slots
            let fit = BoardMetrics.scale(pedals: slots.count, size: geo.size)
            let ampScale = max(BoardMetrics.minScale, min(fit.scale, (geo.size.width - 2 * BoardMetrics.pad) / BoardMetrics.ampMinWidth))
            VStack(spacing: 0) {
                Spacer(minLength: BoardMetrics.pad)
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(slots.enumerated()), id: \.element.id) { i, slot in
                            if i > 0 { Connector() }
                            PedalCard(model: model, slot: slot, index: i, count: slots.count)
                        }
                        if !slots.isEmpty { Connector() }
                        AddPedalButton(model: model)
                    }
                    .padding(.horizontal, BoardMetrics.pad)
                    .frame(minWidth: geo.size.width)
                }
                .scrollIndicators(fit.scrolls ? .visible : .never)
                .frame(height: BoardMetrics.cardHeight * fit.scale + (fit.scrolls ? 14 : 0))
                .environment(\.boardScale, fit.scale)
                Spacer(minLength: BoardMetrics.pad)
                HStack(spacing: 14 * ampScale) {
                    AmpPanel(model: model, pedal: model.rig.amp, kind: .amp)
                    AmpPanel(model: model, pedal: model.rig.cabinet, kind: .cabinet, segmentWidth: 41)
                        .frame(width: 340 * ampScale)
                }
                .padding(.horizontal, BoardMetrics.pad)
                .padding(.bottom, BoardMetrics.pad)
                .environment(\.boardScale, ampScale)
            }
            .onChange(of: "\(slots.count)|\(Int(fit.scale * 20))|\(fit.scrolls)", initial: true) {
                Log.info(String(format: "board layout pedals=%d scale=%.2f amp=%.2f scroll=%@ size=%.0fx%.0f",
                                slots.count, fit.scale, ampScale, fit.scrolls ? "yes" : "no", geo.size.width, geo.size.height))
            }
        }
        .background(Theme.background)
    }

    private func nameSheetView(_ kind: NameSheet) -> some View {
        let valid = !newName.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text(kind == .rename ? "Rename template" : "Save as new template").font(.headline)
            if kind == .saveAs {
                Text("Saves the board as it is now, under My Templates.").font(.caption).foregroundStyle(.secondary)
            }
            TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 300)
                .onSubmit { if valid { commitName(kind) } }
            HStack {
                Spacer()
                Button("Cancel") { nameSheet = nil }.keyboardShortcut(.cancelAction)
                Button(kind == .rename ? "Rename" : "Save") { commitName(kind) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
        }
        .padding(20)
        .onAppear {
            switch kind {
            case .rename: newName = model.current.name
            case .saveAs: newName = model.current.builtIn ? "My \(model.current.name)" : model.current.name + " copy"
            }
        }
    }

    private func commitName(_ kind: NameSheet) {
        switch kind {
        case .rename: model.renameCurrent(newName)
        case .saveAs: model.saveAs(newName)
        }
        let next = pendingSwitch
        nameSheet = nil
        if let next { model.load(next) }
        pendingSwitch = nil
    }
}
