import Foundation

public struct PedalSetting: Codable, Equatable, Identifiable {
    public var id: UUID
    public var kind: PedalKind
    public var enabled: Bool
    public var values: [String: Float]

    public init(id: UUID = UUID(), _ kind: PedalKind, enabled: Bool = true, _ values: [String: Float] = [:]) {
        self.id = id
        self.kind = kind
        self.enabled = enabled
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decode(PedalKind.self, forKey: .kind)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        values = try c.decodeIfPresent([String: Float].self, forKey: .values) ?? [:]
    }

    public func makePedal() -> Pedal {
        let p = kind.make()
        p.enabled = enabled
        p.apply(values)
        return p
    }
}

public struct Preset: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var builtIn: Bool
    public var pedals: [PedalSetting]
    public var amp: PedalSetting
    public var cabinet: PedalSetting

    public init(id: UUID = UUID(), name: String, builtIn: Bool = false, pedals: [PedalSetting],
                amp: PedalSetting = PedalSetting(.amp), cabinet: PedalSetting = PedalSetting(.cabinet)) {
        self.id = id
        self.name = name
        self.builtIn = builtIn
        self.pedals = pedals
        self.amp = amp
        self.cabinet = cabinet
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        builtIn = try c.decodeIfPresent(Bool.self, forKey: .builtIn) ?? false
        pedals = try c.decodeIfPresent([PedalSetting].self, forKey: .pedals) ?? []
        amp = try c.decodeIfPresent(PedalSetting.self, forKey: .amp) ?? PedalSetting(.amp)
        cabinet = try c.decodeIfPresent(PedalSetting.self, forKey: .cabinet) ?? PedalSetting(.cabinet)
    }
}

public enum Templates {
    public static let srv = Preset(
        id: UUID(uuidString: "5A5A0000-0000-0000-0000-000000000001")!,
        name: "SRV — Texas Blues", builtIn: true,
        pedals: [
            PedalSetting(.wah, enabled: false, ["sensitivity": 0.55, "resonance": 0.65, "level": 0.5]),
            PedalSetting(.fuzz, enabled: false, ["fuzz": 0.75, "volume": 0.45]),
            PedalSetting(.screamer, enabled: true, ["drive": 0.2, "tone": 0.55, "level": 0.75]),
            PedalSetting(.vibe, enabled: false, ["speed": 1.6, "intensity": 0.75, "mode": 0, "level": 0.5]),
        ],
        amp: PedalSetting(.amp, ["gain": 0.45, "bass": 0.45, "mid": 0.6, "treble": 0.65, "reverb": 0.3, "master": 0.55]),
        cabinet: PedalSetting(.cabinet, ["model": 0, "level": 0.5]))

    public static let littleWing = Preset(
        id: UUID(uuidString: "5A5A0000-0000-0000-0000-000000000003")!,
        name: "Hendrix — Little Wing", builtIn: true,
        pedals: [
            PedalSetting(.overdrive, enabled: false, ["drive": 0.3, "tone": 0.55, "level": 0.55]),
            PedalSetting(.rotary, enabled: true, ["speed": 0, "depth": 0.7, "level": 0.5]),
            PedalSetting(.reverb, enabled: true, ["size": 0.5, "damp": 0.5, "mix": 0.18]),
        ],
        amp: PedalSetting(.amp, ["voice": 1, "gain": 0.45, "bass": 0.45, "mid": 0.55, "treble": 0.6, "reverb": 0, "master": 0.65]),
        cabinet: PedalSetting(.cabinet, ["model": 1, "level": 0.55]))

    public static let clean = Preset(
        id: UUID(uuidString: "5A5A0000-0000-0000-0000-000000000002")!,
        name: "Clean Amp", builtIn: true, pedals: [],
        amp: PedalSetting(.amp, ["gain": 0.2, "bass": 0.5, "mid": 0.5, "treble": 0.6, "reverb": 0.2, "master": 0.5]),
        cabinet: PedalSetting(.cabinet, ["model": 0, "level": 0.5]))

    public static let builtIn = [srv, littleWing, clean]
}

public final class PresetStore {
    public let url: URL
    public private(set) var user: [Preset] = []

    public static var defaultURL: URL {
        Storage.supportDir.appendingPathComponent("presets.json")
    }

    public init(url: URL = PresetStore.defaultURL) {
        self.url = url
        load()
    }

    public var all: [Preset] { Templates.builtIn + user }

    public func load() {
        guard let data = try? Data(contentsOf: url) else {
            Log.info("presets: none at \(url.path)")
            return
        }
        do {
            user = try JSONDecoder().decode([Preset].self, from: data)
            Log.info("presets: loaded \(user.count) from \(url.path)")
        } catch {
            Log.error("presets: decode failed \(error)")
        }
    }

    @discardableResult
    public func save(_ preset: Preset) -> Preset {
        var p = preset
        p.builtIn = false
        if let i = user.firstIndex(where: { $0.id == p.id }) {
            user[i] = p
        } else {
            user.append(p)
        }
        persist()
        Log.info("presets: saved '\(p.name)' id=\(p.id)")
        return p
    }

    public func delete(_ id: UUID) {
        user.removeAll { $0.id == id }
        persist()
        Log.info("presets: deleted id=\(id)")
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(user).write(to: url, options: .atomic)
        } catch {
            Log.error("presets: write failed \(error)")
        }
    }
}
