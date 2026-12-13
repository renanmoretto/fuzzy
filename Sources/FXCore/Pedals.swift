import Foundation

extension NoiseGate: Pedal {
    public var params: [Param] { [Param(self, \.thresholdDB, "threshold", "Thresh", -90...(-20), -60, .db)] }
}

extension Overdrive: Pedal {
    public var params: [Param] {
        [Param(self, \.drive, "drive", "Drive", 0...1, 0.5),
         Param(self, \.tone, "tone", "Tone", 0...1, 0.5),
         Param(self, \.level, "level", "Level", 0...1, 0.5)]
    }
}

extension Delay: Pedal {
    public var params: [Param] {
        [Param(self, \.timeMs, "time", "Time", 40...1500, 350, .ms),
         Param(self, \.feedback, "feedback", "Repeats", 0...0.9, 0.35),
         Param(self, \.mix, "mix", "Mix", 0...1, 0.3)]
    }
}

extension Reverb: Pedal {
    public var params: [Param] {
        [Param(self, \.size, "size", "Size", 0...1, 0.6),
         Param(self, \.damp, "damp", "Damp", 0...1, 0.4),
         Param(self, \.mix, "mix", "Mix", 0...1, 0.25)]
    }
}

extension Volume: Pedal {
    public var params: [Param] { [Param(self, \.db, "db", "Volume", -60...12, 0, .db)] }
}

public enum PedalKind: String, Codable, CaseIterable, Identifiable {
    case wah, fuzz, screamer, overdrive, vibe, rotary, feedback, delay, spring, reverb, gate, volume, amp, cabinet

    public var id: String { rawValue }

    public static let boardKinds: [PedalKind] = [.wah, .fuzz, .screamer, .overdrive, .vibe, .rotary, .feedback, .delay, .spring, .reverb, .gate, .volume]

    public var title: String {
        switch self {
        case .wah: return "Envelope Wah"
        case .fuzz: return "Germanium Fuzz"
        case .screamer: return "Green Screamer"
        case .overdrive: return "Overdrive"
        case .vibe: return "Vibe"
        case .rotary: return "Rotary Speaker"
        case .feedback: return "Feedback"
        case .delay: return "Delay"
        case .spring: return "Spring Reverb"
        case .reverb: return "Hall Reverb"
        case .gate: return "Noise Gate"
        case .volume: return "Volume"
        case .amp: return "Amp"
        case .cabinet: return "Cabinet"
        }
    }

    public func make() -> Pedal {
        switch self {
        case .wah: return AutoWah()
        case .fuzz: return Fuzz()
        case .screamer: return Screamer()
        case .overdrive: return Overdrive()
        case .vibe: return Vibe()
        case .rotary: return Rotary()
        case .feedback: return Feedback()
        case .delay: return Delay()
        case .spring: return SpringReverb()
        case .reverb: return Reverb()
        case .gate: return NoiseGate()
        case .volume: return Volume()
        case .amp: return Amp()
        case .cabinet: return Cabinet()
        }
    }
}
