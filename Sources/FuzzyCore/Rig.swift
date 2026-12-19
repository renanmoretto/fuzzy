import Foundation

public final class Rig {
    public struct Slot: Identifiable {
        public let id: UUID
        public let kind: PedalKind
        public let pedal: Pedal
    }

    public let chain: FXChain
    public private(set) var amp = Amp()
    public private(set) var cabinet = Cabinet()
    public private(set) var slots: [Slot] = []
    private var ampID = UUID()
    private var cabinetID = UUID()

    public init(chain: FXChain) {
        self.chain = chain
    }

    public func load(_ preset: Preset) {
        slots = preset.pedals.map { Slot(id: $0.id, kind: $0.kind, pedal: $0.makePedal()) }
        ampID = preset.amp.id
        cabinetID = preset.cabinet.id
        amp = Amp()
        amp.enabled = preset.amp.enabled
        amp.apply(preset.amp.values)
        cabinet = Cabinet()
        cabinet.enabled = preset.cabinet.enabled
        cabinet.apply(preset.cabinet.values)
        Log.info("rig load '\(preset.name)' pedals=\(slots.count)")
        commit()
    }

    @discardableResult
    public func add(_ kind: PedalKind) -> Slot {
        let slot = Slot(id: UUID(), kind: kind, pedal: kind.make())
        slots.append(slot)
        Log.info("rig add \(kind.title)")
        commit()
        return slot
    }

    public func remove(_ id: UUID) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        let s = slots.remove(at: i)
        Log.info("rig remove \(s.kind.title)")
        commit()
    }

    public func move(_ id: UUID, by offset: Int) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        let j = min(max(i + offset, 0), slots.count - 1)
        guard i != j else { return }
        slots.swapAt(i, j)
        Log.info("rig move \(slots[j].kind.title) \(i)->\(j)")
        commit()
    }

    public func move(_ id: UUID, to index: Int) {
        guard let i = slots.firstIndex(where: { $0.id == id }) else { return }
        let s = slots.remove(at: i)
        let j = min(max(index, 0), slots.count)
        slots.insert(s, at: j)
        Log.info("rig move \(s.kind.title) \(i)->\(j)")
        commit()
    }

    public func snapshot(name: String, id: UUID = UUID()) -> Preset {
        Preset(id: id, name: name,
               pedals: slots.map { PedalSetting(id: $0.id, $0.kind, enabled: $0.pedal.enabled, $0.pedal.values) },
               amp: PedalSetting(id: ampID, .amp, enabled: amp.enabled, amp.values),
               cabinet: PedalSetting(id: cabinetID, .cabinet, enabled: cabinet.enabled, cabinet.values))
    }

    private func commit() {
        chain.setPedals(slots.map(\.pedal) + [amp, cabinet])
    }
}
