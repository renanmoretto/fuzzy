import Foundation

public protocol Effect: AnyObject {
    var name: String { get }
    var enabled: Bool { get set }
    func prepare(sampleRate: Double)
    func process(_ buffer: UnsafeMutablePointer<Float>, count: Int)
}

@inline(__always)
func onePoleCoef(cutoff: Double, sampleRate: Double) -> Float {
    Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
}

@inline(__always)
func timeCoef(ms: Double, sampleRate: Double) -> Float {
    Float(exp(-1 / (ms * 0.001 * sampleRate)))
}

@inline(__always)
public func dbToGain(_ db: Float) -> Float {
    powf(10, db / 20)
}

public func peak(_ buffer: UnsafePointer<Float>, count: Int) -> Float {
    var p: Float = 0
    for i in 0..<count {
        let a = abs(buffer[i])
        if a > p { p = a }
    }
    return p
}

public enum ParamStyle: Equatable {
    case percent
    case db
    case hz
    case ms
    case choice([String])
}

public struct Param {
    public let key: String
    public let label: String
    public let range: ClosedRange<Float>
    public let defaultValue: Float
    public let style: ParamStyle
    let getter: () -> Float
    let setter: (Float) -> Void

    public init<T: AnyObject>(_ owner: T, _ path: ReferenceWritableKeyPath<T, Float>, _ key: String, _ label: String,
                              _ range: ClosedRange<Float> = 0...1, _ defaultValue: Float, _ style: ParamStyle = .percent) {
        self.key = key
        self.label = label
        self.range = range
        self.defaultValue = defaultValue
        self.style = style
        getter = { owner[keyPath: path] }
        setter = { owner[keyPath: path] = $0 }
    }

    public var value: Float {
        get { getter() }
        nonmutating set { setter(min(max(newValue, range.lowerBound), range.upperBound)) }
    }

    public var display: String {
        let v = value
        switch style {
        case .percent: return String(format: "%.1f", (v - range.lowerBound) / (range.upperBound - range.lowerBound) * 10)
        case .db: return String(format: "%.0f dB", v)
        case .hz: return v >= 1000 ? String(format: "%.1f kHz", v / 1000) : String(format: v < 20 ? "%.1f Hz" : "%.0f Hz", v)
        case .ms: return String(format: "%.0f ms", v)
        case .choice(let names): return names[min(max(Int(v.rounded()), 0), names.count - 1)]
        }
    }
}

public protocol Pedal: Effect {
    var params: [Param] { get }
}

public extension Pedal {
    func param(_ key: String) -> Param? { params.first { $0.key == key } }

    var values: [String: Float] {
        Dictionary(params.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
    }

    func apply(_ values: [String: Float]) {
        for p in params {
            if let v = values[p.key] { p.value = v }
        }
    }

    func resetToDefaults() {
        for p in params { p.value = p.defaultValue }
    }
}
