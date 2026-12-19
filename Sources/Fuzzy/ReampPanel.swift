import FuzzyCore
import SwiftUI
import UniformTypeIdentifiers

struct ReampPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var meters: Meters

    private var recording: Bool { model.recorder?.dry == true }
    private var playing: Bool { model.loop != nil }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Button {
                        if recording { model.stopRecording() }
                        else { model.startRecording(dry: true) }
                    } label: {
                        Label(recording ? "Stop" : "Record Dry", systemImage: recording ? "stop.fill" : "record.circle")
                            .foregroundStyle(.red)
                    }
                    .disabled(!model.running || playing || model.loadingTake || (model.recorder != nil && !recording))
                    .help("Save the guitar before effects and monitor your board")
                    Button("Open…", action: chooseTake)
                        .disabled(model.recorder != nil || model.loadingTake)
                        .help("Open a mono dry WAV")
                }
                if let take = model.take, !recording {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([take.url])
                    } label: {
                        Label(take.url.deletingPathExtension().lastPathComponent, systemImage: "folder")
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .font(.caption).foregroundStyle(.secondary)
                    .help(take.url.lastPathComponent)
                } else {
                    Text(model.includeMacAudio ? "Dry WAV + Mac audio" : "Dry WAV • guitar only")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 174, alignment: .leading)

            if recording || model.loadingTake || model.take == nil {
                Divider().frame(height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    if recording {
                        Text("Recording dry guitar  \(time(meters.recordSeconds))")
                            .foregroundStyle(.red).monospacedDigit()
                        Text("You’re hearing your board. Stop to load this take.").foregroundStyle(.secondary)
                    } else if model.loadingTake {
                        Text("Loading waveform…")
                    } else {
                        Text("Play once, then dial in your tone.").fontWeight(.semibold)
                        Text(model.running ? "Record Dry keeps the raw guitar. Stop and press Loop to try pedals and templates." :
                             "Start audio with Space to record, or open a dry take.")
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            } else if let take = model.take {
                Button(action: model.toggleLoop) {
                    Label(playing ? "Stop" : "Loop", systemImage: playing ? "stop.fill" : "play.fill")
                        .frame(width: 60, height: 27)
                }
                .buttonStyle(.borderedProminent)
                .tint(playing ? Color.orange : Theme.green)
                .disabled(!model.running || model.recorder != nil)
                .help(model.running ? "Loop through your current board. Stop to hear live input." : "Start audio with Space to loop")

                VStack(spacing: 4) {
                    LoopWaveform(take: take, range: $model.selection,
                                 playhead: playing ? meters.playhead : nil)
                        .frame(height: 40)
                    HStack(spacing: 8) {
                        Text("\(time(Double(model.selection.lowerBound) / take.rate)) – \(time(Double(model.selection.upperBound) / take.rate))")
                            .monospacedDigit()
                        Button("Full take") { model.selection = 0..<take.count }
                            .buttonStyle(.link)
                            .disabled(model.selection.count == take.count)
                        Spacer(minLength: 0)
                        Text(playing ? "Looping • live input muted" : "Drag edges to trim")
                    }
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .lineLimit(1)
                }
                controls(take)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.panel)
    }

    private func controls(_ take: ReampTake) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack {
                Toggle("Dry", isOn: $model.dryPreview)
                    .toggleStyle(.button)
                    .help("Audition the loop without pedals, amp or cabinet. Export always uses your board.")
                Button(model.exporting ? "Exporting…" : "Export WAV", action: model.exportLoop)
                    .disabled(model.exporting || model.recorder != nil || model.bypass)
                    .help(model.bypass ? "Turn off bypass to export" : "Save one processed pass with effect tails to Music/Fuzzy")
            }
            if take.hasBacking {
                HStack {
                    Toggle("Backing", isOn: $model.playBacking)
                    Slider(value: $model.macAudioDB, in: -30...0, step: 1)
                        .frame(width: 100)
                        .disabled(!model.playBacking)
                        .accessibilityLabel("Backing volume")
                    Text(String(format: "%.0f dB", model.macAudioDB)).monospacedDigit().frame(width: 44)
                }
            } else if model.dryPreview {
                Text("Dry preview • export uses effects")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }

    private func chooseTake() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav]
        panel.directoryURL = Recorder.takesDirectory
        panel.message = "Select the mono guitar WAV. A matching .backing.wav loads automatically."
        panel.begin { response in
            if response == .OK, let url = panel.url { model.openTake(url) }
        }
    }

    private func time(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
}

private struct LoopWaveform: View {
    let take: ReampTake
    @Binding var range: Range<Int>
    let playhead: Int?
    @State private var draggingStart: Bool?

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            let scale = w / CGFloat(take.count)
            let start = scale * CGFloat(range.lowerBound)
            let end = scale * CGFloat(range.upperBound)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.background))
                context.fill(Path(CGRect(x: start, y: 0, width: end - start, height: h)), with: .color(Theme.green.opacity(0.16)))
                var bars = Path()
                let columns = max(1, Int(w / 2))
                for i in 0..<columns {
                    let first = i * take.peaks.count / columns
                    let last = max(first + 1, (i + 1) * take.peaks.count / columns)
                    let a = max(0.6, CGFloat(take.peaks[first..<last].max() ?? 0) * h * 0.46)
                    let x = (CGFloat(i) + 0.5) * w / CGFloat(columns)
                    bars.move(to: CGPoint(x: x, y: h / 2 - a))
                    bars.addLine(to: CGPoint(x: x, y: h / 2 + a))
                }
                context.stroke(bars, with: .color(Theme.ink.opacity(0.75)), lineWidth: 1.2)
                for x in [start, end] {
                    let edge = max(0, min(w - 6, x - 3))
                    context.fill(Path(CGRect(x: edge, y: 0, width: 6, height: h)), with: .color(Theme.green))
                    context.fill(Path(CGRect(x: edge + 2, y: h / 3, width: 2, height: h / 3)), with: .color(.white))
                }
                if let playhead {
                    context.fill(Path(CGRect(x: CGFloat(playhead) * scale, y: 0, width: 2, height: h)), with: .color(.orange))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                let x = value.startLocation.x
                let leading = draggingStart ?? (abs(x - start) < abs(x - end))
                draggingStart = leading
                let frame = Int(value.location.x / max(scale, .leastNonzeroMagnitude))
                let gap = min(take.count, Int(take.rate * 0.05))
                if leading {
                    range = max(0, min(frame, range.upperBound - gap))..<range.upperBound
                } else {
                    range = range.lowerBound..<min(take.count, max(frame, range.lowerBound + gap))
                }
            }.onEnded { _ in draggingStart = nil })
            .help("Drag either end to set the loop. The original file stays intact.")
        }
    }
}
