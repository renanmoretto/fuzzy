import Foundation

final class CabinetMic {
    var model: Float = 0
    var position: Float = 0.45
    var distance: Float = 0.35

    var params: [Param] {
        [Param(self, \.model, "mic", "Mic", 0...2, 0, .choice(["Off", "Dynamic", "Ribbon"])),
         Param(self, \.position, "position", "Position", 0...1, 0.45),
         Param(self, \.distance, "distance", "Distance", 0...1, 0.35)]
    }

    private var rate = 48000.0
    private var key: (Int, Float, Float) = (0, 0, 0)
    private var proximity = Biquad()
    private var presence = Biquad()
    private var axis = Biquad()
    private var roomTone = Biquad()
    private var taps: [(delay: Int, gain: Float)] = []
    private var history: [Float] = []
    private var cursor = 0
    private var available = 0

    func prepare(sampleRate: Double) {
        rate = sampleRate
        let paths: [(Double, Float)] = [
            (1.7, 0.32), (3.9, -0.24), (6.2, 0.21), (8.7, 0.18),
            (11.4, -0.14), (14.8, 0.12), (18.3, -0.10), (23.6, 0.07)
        ]
        taps = paths.map { (max(1, Int(($0.0 * sampleRate / 1000).rounded())), $0.1) }
        history = Array(repeating: 0, count: taps.last!.delay + 1)
        cursor = 0
        key = (0, 0, 0)
        roomTone.lowpass(3400, q: 0.6, sampleRate: rate)
        reset()
    }

    private func reset() {
        available = 0
        proximity.reset()
        presence.reset()
        axis.reset()
        roomTone.reset()
    }

    func process(_ buffer: UnsafeMutablePointer<Float>, count: Int) {
        let mic = Int(model.rounded())
        let edge = position
        let far = distance
        guard mic != 0, !history.isEmpty else {
            if key.0 != 0 { reset(); key.0 = 0 }
            return
        }
        if key != (mic, edge, far) {
            key = (mic, edge, far)
            let ribbon = mic == 2
            let bass = (ribbon ? 4.0 : 2.6) * (1 - Double(far)) - 1.5
            proximity.lowShelf(200, gainDB: bass, sampleRate: rate)
            presence.peaking(ribbon ? 1550 : 3900, q: 1.35, gainDB: ribbon ? 1.2 : 3, sampleRate: rate)
            let loss = 9 * Double(edge) * (1 - 0.4 * Double(far)) + 3 * Double(far)
            axis.highShelf(2250, gainDB: (ribbon ? -3 : 0) - loss, sampleRate: rate)
        }
        let room = 0.06 + 0.72 * far
        let scale = 1 / sqrtf(1 + 0.28 * room * room)
        for i in 0..<count {
            let direct = axis.process(presence.process(proximity.process(buffer[i])))
            history[cursor] = roomTone.process(direct)
            var reflected: Float = 0
            for tap in taps {
                if tap.delay > available { break }
                let index = cursor - tap.delay
                reflected += tap.gain * history[index < 0 ? index + history.count : index]
            }
            available = min(available + 1, history.count)
            cursor += 1
            if cursor == history.count { cursor = 0 }
            buffer[i] = (direct + room * reflected) * scale
        }
    }
}
