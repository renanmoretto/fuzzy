import Foundation

public struct Session: Codable, Equatable {
    public var template: Preset
    public var board: Preset
    public var masterDB: Float
    public var bufferFrames: Int
    public var inputChannel: Int
    public var inputName: String?
    public var outputName: String?

    public init(template: Preset, board: Preset, masterDB: Float, bufferFrames: Int, inputChannel: Int,
                inputName: String? = nil, outputName: String? = nil) {
        self.template = template
        self.board = board
        self.masterDB = masterDB
        self.bufferFrames = bufferFrames
        self.inputChannel = inputChannel
        self.inputName = inputName
        self.outputName = outputName
    }
}

public final class SessionStore {
    public let url: URL
    private var last: Session?

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FXHub/session.json")
    }

    public init(url: URL = SessionStore.defaultURL) {
        self.url = url
    }

    public func load() -> Session? {
        guard let data = try? Data(contentsOf: url) else {
            Log.info("session: none at \(url.path)")
            return nil
        }
        do {
            let s = try JSONDecoder().decode(Session.self, from: data)
            last = s
            Log.info("session: loaded template='\(s.template.name)' pedals=\(s.board.pedals.count) master=\(s.masterDB) buffer=\(s.bufferFrames) in=\(s.inputName ?? "auto") out=\(s.outputName ?? "auto")")
            return s
        } catch {
            Log.error("session: decode failed \(error)")
            return nil
        }
    }

    public func save(_ s: Session) {
        guard s != last else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(s).write(to: url, options: .atomic)
            last = s
            Log.info("session: saved template='\(s.template.name)'")
        } catch {
            Log.error("session: write failed \(error)")
        }
    }
}
