import Foundation

public enum Storage {
    public static var supportDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fuzzy")
    }

    public static func migrateFromFXHub() {
        let fm = FileManager.default
        let legacy = supportDir.deletingLastPathComponent().appendingPathComponent("FXHub")
        guard fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: supportDir.path) else { return }
        do {
            try fm.copyItem(at: legacy, to: supportDir)
            Log.info("storage: copied \(legacy.path) -> \(supportDir.path)")
        } catch {
            Log.error("storage: migration from \(legacy.path) failed: \(error)")
        }
    }
}
