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
    public static let srvID = UUID(uuidString: "5A5A0000-0000-0000-0000-000000000001")!
    public static let littleWingID = UUID(uuidString: "5A5A0000-0000-0000-0000-000000000003")!

    public static let directory: URL? = {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("templates"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("templates"),
        ].compactMap { $0 }
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }()

    public static let builtIn: [Preset] = {
        guard let dir = directory else {
            Log.error("templates: no templates folder found")
            return []
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var presets: [Preset] = []
        for file in files where file.pathExtension == "json" {
            do {
                var p = try JSONDecoder().decode(Preset.self, from: Data(contentsOf: file))
                p.builtIn = true
                presets.append(p)
            } catch {
                Log.error("templates: \(file.lastPathComponent) failed to load: \(error)")
            }
        }
        presets.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        Log.info("templates: loaded \(presets.count) from \(dir.path): \(presets.map(\.name).joined(separator: ", "))")
        return presets
    }()

    public static var srv: Preset { find(srvID) }
    public static var littleWing: Preset { find(littleWingID) }

    private static func find(_ id: UUID) -> Preset {
        if let p = builtIn.first(where: { $0.id == id }) { return p }
        Log.warn("templates: \(id) missing, using an empty board")
        return Preset(id: id, name: "Empty", builtIn: true, pedals: [])
    }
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
