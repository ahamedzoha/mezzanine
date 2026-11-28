import Foundation

/// User-controlled ten-band equalizer settings.
public struct EqualizerSettings: Sendable, Hashable, Codable {
    public static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let gainRange: ClosedRange<Double> = -12...12
    public static let flat = EqualizerSettings()

    public enum Preset: String, Sendable, Hashable, Codable, CaseIterable {
        case flat, bassBoost, bassReduce, trebleBoost, trebleReduce, vocal, loudness, acoustic, electronic

        public var label: String {
            switch self {
            case .flat: "Flat"
            case .bassBoost: "Bass Boost"
            case .bassReduce: "Bass Reduce"
            case .trebleBoost: "Treble Boost"
            case .trebleReduce: "Treble Reduce"
            case .vocal: "Vocal"
            case .loudness: "Loudness"
            case .acoustic: "Acoustic"
            case .electronic: "Electronic"
            }
        }

        public var gains: [Double] {
            switch self {
            case .flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            case .bassBoost: [5, 4, 3, 2, 0, 0, 0, 0, 0, 0]
            case .bassReduce: [-5, -4, -3, -2, 0, 0, 0, 0, 0, 0]
            case .trebleBoost: [0, 0, 0, 0, 0, 0, 1, 2, 4, 5]
            case .trebleReduce: [0, 0, 0, 0, 0, 0, -1, -2, -4, -5]
            case .vocal: [-2, -1, 0, 2, 4, 4, 2, 0, -1, -2]
            case .loudness: [4, 3, 1, 0, -1, -1, 0, 1, 3, 4]
            case .acoustic: [3, 2, 1, 0, 1, 2, 3, 3, 2, 1]
            case .electronic: [4, 3, 1, 0, -1, 2, 1, 2, 3, 4]
            }
        }
    }

    public var isEnabled: Bool
    public private(set) var preampDB: Double
    public private(set) var gains: [Double]

    /// Invalid values become zero; bands are padded, truncated, and clamped.
    public init(isEnabled: Bool = false, preampDB: Double = 0, gains: [Double] = []) {
        self.isEnabled = isEnabled
        self.preampDB = Self.normalized(preampDB)
        self.gains = Array(gains.prefix(10).map(Self.normalized) + Array(repeating: 0, count: max(0, 10 - gains.count)))
    }

    public mutating func setGain(_ db: Double, band: Int) {
        guard gains.indices.contains(band) else { return }
        gains[band] = Self.normalized(db)
    }

    public mutating func setPreamp(_ db: Double) { preampDB = Self.normalized(db) }

    public mutating func apply(_ preset: Preset) {
        gains = preset.gains
        preampDB = 0
    }

    public var matchingPreset: Preset? {
        guard abs(preampDB) <= 0.05 else { return nil }
        return Preset.allCases.first { preset in zip(gains, preset.gains).allSatisfy { abs($0 - $1) <= 0.05 } }
    }

    public var isFlat: Bool { abs(preampDB) <= 0.05 && gains.allSatisfy { abs($0) <= 0.05 } }
    public var headroomPreampDB: Double { min(max(preampDB - max(0, gains.max() ?? 0), -24), 12) }
    public var isAudible: Bool { isEnabled && !isFlat }

    private static func normalized(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, gainRange.lowerBound), gainRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey { case isEnabled, preampDB, gains }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(isEnabled: try values.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false,
                  preampDB: try values.decodeIfPresent(Double.self, forKey: .preampDB) ?? 0,
                  gains: try values.decodeIfPresent([Double].self, forKey: .gains) ?? [])
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(isEnabled, forKey: .isEnabled)
        try values.encode(preampDB, forKey: .preampDB)
        try values.encode(gains, forKey: .gains)
    }
}
