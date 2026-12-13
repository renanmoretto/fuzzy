import CoreAudio
import FXCore
import SwiftUI
import UniformTypeIdentifiers

extension PedalKind {
    var color: Color {
        switch self {
        case .wah: return Color(red: 0.45, green: 0.25, blue: 0.6)
        case .fuzz: return Color(red: 0.72, green: 0.16, blue: 0.14)
        case .screamer: return Color(red: 0.16, green: 0.55, blue: 0.3)
        case .overdrive: return Color(red: 0.85, green: 0.65, blue: 0.1)
        case .vibe: return Color(red: 0.22, green: 0.22, blue: 0.26)
        case .delay: return Color(red: 0.1, green: 0.5, blue: 0.55)
        case .spring: return Color(red: 0.5, green: 0.36, blue: 0.22)
        case .reverb: return Color(red: 0.18, green: 0.35, blue: 0.7)
        case .gate: return Color(red: 0.4, green: 0.42, blue: 0.45)
        case .volume: return Color(red: 0.32, green: 0.34, blue: 0.38)
        case .amp: return Color(red: 0.12, green: 0.12, blue: 0.13)
        case .cabinet: return Color(red: 0.3, green: 0.22, blue: 0.16)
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
                    Capsule().fill(Color.white.opacity(0.08))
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

struct RotaryKnob: View {
    let param: Param
    let tint: Color
    let size: CGFloat
    let onChange: (Float) -> Void
    let onCommit: () -> Void
    @State private var dragStart: Float?

    private var fraction: Double {
        Double((param.value - param.range.lowerBound) / (param.range.upperBound - param.range.lowerBound))
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .trim(from: 0, to: 0.75 * fraction)
                    .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.32), Color(white: 0.1)], center: .topLeading, startRadius: 1, endRadius: size))
                    .padding(6)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                Capsule()
                    .fill(Color.white)
                    .frame(width: 2.5, height: size * 0.22)
                    .offset(y: -size * 0.2)
                    .rotationEffect(.degrees(-135 + 270 * fraction))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        if dragStart == nil { dragStart = param.value }
                        let span = param.range.upperBound - param.range.lowerBound
                        let delta = Float(-g.translation.height + g.translation.width) / 160 * span
                        onChange(dragStart! + delta)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        onCommit()
                    }
            )
            .onTapGesture(count: 2) {
                onChange(param.defaultValue)
                onCommit()
            }
            .help("\(param.label): drag up/down, double-click to reset")
            .accessibilityElement()
            .accessibilityLabel(param.label)
            .accessibilityValue(param.display)
            .accessibilityAdjustableAction { dir in
                let step = (param.range.upperBound - param.range.lowerBound) / 20
                onChange(param.value + (dir == .increment ? step : -step))
                onCommit()
            }
            Text(param.label.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Text(param.display).font(.system(size: 9).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
        }
    }
}

struct ChoiceSwitch: View {
    let param: Param
    let names: [String]
    let onChange: (Float) -> Void
    let onCommit: () -> Void

    var body: some View {
        VStack(spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { segments }
                VStack(spacing: 0) { segments }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            Text(param.label.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }

    private var segments: some View {
        ForEach(Array(names.enumerated()), id: \.offset) { i, name in
            let on = Int(param.value.rounded()) == i
            Button {
                onChange(Float(i))
                onCommit()
            } label: {
                Text(name)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(on ? Color.white.opacity(0.85) : Color.black.opacity(0.3))
                    .foregroundStyle(on ? Color.black : Color.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
    }
}

struct ParamControl: View {
    @ObservedObject var model: AppModel
    let pedal: Pedal
    let param: Param
    let size: CGFloat

    var body: some View {
        if case .choice(let names) = param.style {
            ChoiceSwitch(param: param, names: names, onChange: { model.set(param, $0) }, onCommit: { model.committed(pedal, param) })
        } else {
            RotaryKnob(param: param, tint: .white, size: size, onChange: { model.set(param, $0) }, onCommit: { model.committed(pedal, param) })
        }
    }
}

struct Footswitch: View {
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)], startPoint: .top, endPoint: .bottom))
                Circle().fill(Color(white: on ? 0.72 : 0.62)).padding(5)
            }
            .frame(width: 38, height: 38)
            .shadow(color: .black.opacity(0.5), radius: 2, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

struct LED: View {
    let on: Bool

    var body: some View {
        Circle()
            .fill(on ? Color.red : Color(red: 0.25, green: 0.05, blue: 0.05))
            .frame(width: 9, height: 9)
            .shadow(color: on ? .red : .clear, radius: on ? 5 : 0)
    }
}

struct PedalCard: View {
    @ObservedObject var model: AppModel
    let slot: Rig.Slot
    let index: Int
    let count: Int
    @State private var hovering = false

    var body: some View {
        let pedal = slot.pedal
        let params = pedal.params
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                Button { model.move(slot.id, by: -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(index == 0).help("Move left")
                Spacer()
                LED(on: pedal.enabled)
                Spacer()
                Button { model.move(slot.id, by: 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(index == count - 1).help("Move right")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.25))
            .font(.caption.bold())

            LazyVGrid(columns: [GridItem(.fixed(56)), GridItem(.fixed(56))], spacing: 10) {
                ForEach(params, id: \.key) { p in
                    ParamControl(model: model, pedal: pedal, param: p, size: 42)
                }
            }
            Spacer(minLength: 0)
            Text(slot.kind.title.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(1)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Footswitch(on: pedal.enabled) { model.setEnabled(pedal, !pedal.enabled) }
        }
        .padding(10)
        .frame(width: 140, height: 290)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [slot.kind.color.opacity(1), slot.kind.color.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { model.remove(slot.id) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .help("Remove pedal")
            }
        }
        .opacity(pedal.enabled ? 1 : 0.8)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(pedal.enabled ? "Turn Off" : "Turn On") { model.setEnabled(pedal, !pedal.enabled) }
            Button("Move Left") { model.move(slot.id, by: -1) }.disabled(index == 0)
            Button("Move Right") { model.move(slot.id, by: 1) }.disabled(index == count - 1)
            Button("Reset Knobs") { model.reset(pedal) }
            Divider()
            Button("Remove", role: .destructive) { model.remove(slot.id) }
        }
        .draggable(slot.id.uuidString)
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first, let id = UUID(uuidString: s), id != slot.id else { return false }
            model.move(id, to: index)
            return true
        }
    }
}

struct AddPedalCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            ForEach(PedalKind.boardKinds) { kind in
                Button(kind.title) { model.add(kind) }
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 28, weight: .light))
                Text("Add pedal").font(.caption)
            }
            .foregroundStyle(.secondary)
            .frame(width: 120, height: 290)
            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct AmpPanel: View {
    @ObservedObject var model: AppModel
    let pedal: Pedal
    let kind: PedalKind
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(kind.title.uppercased()).font(.system(size: 12, weight: .heavy)).tracking(2).foregroundStyle(.white)
                Spacer()
                LED(on: pedal.enabled)
                Toggle("", isOn: Binding(get: { pedal.enabled }, set: { model.setEnabled(pedal, $0) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.mini)
            }
            HStack(spacing: 14) {
                ForEach(pedal.params, id: \.key) { p in
                    ParamControl(model: model, pedal: pedal, param: p, size: 46).frame(minWidth: 56)
                }
            }
            .opacity(pedal.enabled ? 1 : 0.4)
        }
        .padding(14)
        .frame(width: width, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [kind.color.opacity(0.95), kind.color], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(white: 0.6).opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        )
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
                            .fill(i == 0 ? Color.green : Color.white.opacity(0.3))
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
            HealthText(meters: model.meters)
            if model.bypass { Text("BYPASSED").font(.caption.bold()).foregroundStyle(.orange) }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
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

struct TemplateMenu: View {
    @ObservedObject var model: AppModel
    @Binding var savingAs: Bool
    @Binding var confirmDelete: Bool

    var body: some View {
        let modified = model.isModified
        Menu {
            Section("Templates") {
                ForEach(model.presets.filter(\.builtIn)) { p in
                    Button(p.name) { model.load(p) }
                }
            }
            let mine = model.presets.filter { !$0.builtIn }
            if !mine.isEmpty {
                Section("My Templates") {
                    ForEach(mine) { p in Button(p.name) { model.load(p) } }
                }
            }
            Divider()
            Button("Save") { model.saveCurrent() }.disabled(model.current.builtIn || !modified)
            Button("Save As New…") { savingAs = true }
            Button("Revert Changes") { model.reloadCurrent() }.disabled(!modified)
            Button("Delete Template…") { confirmDelete = true }.disabled(model.current.builtIn)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                Text(model.current.name + (modified ? " •" : "")).fontWeight(.semibold)
            }
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Pick a template, or save the current board")
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var showSettings = false
    @State private var savingAs = false
    @State private var confirmDelete = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            DeviceBar(model: model)
            if model.tuning {
                TunerView(tuner: model.tunerModel, running: model.running)
            } else {
                board
            }
        }
        .frame(minWidth: 980, minHeight: 680)
        .background(Color(white: 0.11))
        .preferredColorScheme(.dark)
        .sheet(isPresented: $savingAs) { saveSheet }
        .confirmationDialog("Delete \"\(model.current.name)\"?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { model.deleteCurrent() }
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { model.running ? model.stop() : model.start() } label: {
                Image(systemName: "power")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(model.running ? Color.green : Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help(model.running ? "Stop audio (Space)" : "Start audio (Space)")
            .accessibilityLabel(model.running ? "Stop audio" : "Start audio")

            TemplateMenu(model: model, savingAs: $savingAs, confirmDelete: $confirmDelete)

            Spacer()

            Toggle(isOn: $model.tuning) {
                Label("Tuner", systemImage: "tuningfork")
            }
            .toggleStyle(.button)
            .keyboardShortcut("t", modifiers: [])
            .help("Tuner (T). Mutes output while open.")

            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.masterDB }, set: { model.masterDB = $0 }), in: -40...6) { editing in
                    if !editing { Log.info("master volume \(String(format: "%.1f", model.masterDB)) dB") }
                }
                .frame(width: 110)
                .accessibilityLabel("Master volume")
                Text(String(format: "%+.0f dB", model.masterDB)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44)
            }

            MeterStack(meters: model.meters)

            Button { showSettings.toggle() } label: { Image(systemName: "gearshape.fill") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Buffer, bypass and device rescan")
                .accessibilityLabel("Audio settings")
                .popover(isPresented: $showSettings, arrowEdge: .bottom) { SettingsPanel(model: model) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(white: 0.15))
    }

    private var board: some View {
        let slots = model.rig.slots
        return VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    Image(systemName: "guitars").font(.title2).foregroundStyle(.tertiary)
                    ForEach(Array(slots.enumerated()), id: \.element.id) { i, slot in
                        PedalCard(model: model, slot: slot, index: i, count: slots.count)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    }
                    AddPedalCard(model: model)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 14) {
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                AmpPanel(model: model, pedal: model.rig.amp, kind: .amp, width: 520)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                AmpPanel(model: model, pedal: model.rig.cabinet, kind: .cabinet, width: 220)
                Image(systemName: "speaker.wave.3.fill").font(.title2).foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
        }
    }

    private var saveSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save as new template").font(.headline)
            TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 280)
                .onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel") { savingAs = false }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .onAppear { newName = model.current.builtIn ? "My \(model.current.name)" : model.current.name + " copy" }
    }

    private func save() {
        model.saveAs(newName)
        savingAs = false
    }
}
